import SwiftUI
import AppKit

// MARK: - BankSyncCoordinator
// Drives the Settings → Bank Sync user flow as a small state machine. The
// SettingsView observes `phase` and presents whichever sheet/alert that
// phase corresponds to (credentials → Link → mapping). The coordinator
// also owns the in-flight sync state surfaced as per-connection rows so
// the Settings card can render without per-row VM gymnastics.
//
// Plaid flow has two distinct entry points:
//   • First-time setup    — "Set Up Bank Sync"   → credentials → Link → mapping
//   • Connect another     — "Connect Another"     → Link → mapping
//   • Reauth / fix item   — Settings "Fix" button → update-mode Link → mapping (no-op)
//
// All three converge on the same Link step; only the credentials step is
// gated on whether the user has saved Plaid keys. Link itself runs through
// Hosted Link: Cedar opens the Plaid-hosted flow in the user's browser and
// polls /link/token/get for the result (the webview integration is
// deprecated and OAuth banks can no longer complete inside one).

@Observable
@MainActor
final class BankSyncCoordinator {

    // MARK: - Phase

    enum Phase: Equatable {
        case idle
        case enteringCredentials                    // showing credentials sheet
        case requestingLinkToken                    // hitting /link/token/create
        case authenticating(linkToken: String)      // ASWebAuthenticationSession up
        case awaitingHostedCompletion(linkToken: String)  // fallback poll sheet
        case exchangingPublicToken                  // hitting /item/public_token/exchange
        case fetchingAccounts(connectionId: UUID)   // hitting /accounts/get
        case mappingAccounts(MappingPayload)        // showing PlaidAccountMappingView
        case syncing(connectionId: UUID)            // initial post-mapping sync
    }

    struct MappingPayload: Equatable {
        var connectionId: UUID
        var institutionName: String
        var plaidAccounts: [PlaidAccount]
        /// First-time Link maps every account at once and a cancel should bin
        /// the orphan connection. Relink (adding one account to an existing
        /// connection) must NOT delete the connection on cancel — it owns
        /// other live links. Defaults to the first-time behaviour.
        var deletesConnectionOnCancel: Bool = true

        static func == (lhs: MappingPayload, rhs: MappingPayload) -> Bool {
            lhs.connectionId == rhs.connectionId
                && lhs.institutionName == rhs.institutionName
                && lhs.plaidAccounts.map(\.account_id) == rhs.plaidAccounts.map(\.account_id)
                && lhs.deletesConnectionOnCancel == rhs.deletesConnectionOnCancel
        }
    }

    /// One linked account under a connection, resolved for display in the
    /// Bank Sync card's "Manage Accounts" list. `id` is the
    /// `plaid_account_link.id`, which the unlink action operates on.
    struct LinkedAccountRow: Identifiable, Equatable {
        let id: UUID
        let connectionId: UUID
        let plaidAccountName: String
        let detail: String          // "•••• 1234 · Checking" style sub-line
        let cedarAccountName: String
    }

    /// Per-Cedar-account sync descriptor for the Accounts screen's
    /// "synced · {institution}" badge. Resolves account → link → connection
    /// so a card can render the badge and drive an inline unlink without
    /// touching repositories directly.
    struct SyncedAccountInfo: Equatable {
        let linkId: UUID
        let connectionId: UUID
        let institutionName: String
        let plaidAccountName: String
        let detail: String
    }

    // MARK: - Public state

    var phase: Phase = .idle
    var connections: [PlaidConnection] = []
    /// Per-connection linked accounts, rebuilt alongside `connections` so the
    /// "Manage Accounts" list renders without per-row repo calls in the view.
    var linkedAccountsByConnection: [UUID: [LinkedAccountRow]] = [:]
    /// Cedar account id → its sync descriptor, rebuilt alongside `connections`.
    /// Drives the Accounts screen's per-card "synced · {institution}" badge.
    var syncedAccountInfoByCedarId: [UUID: SyncedAccountInfo] = [:]
    /// Per-connection Plaid accounts that exist at the institution but have no
    /// `plaid_account_link` yet — populated on demand by "Check for new
    /// accounts", consumed by Manage Accounts' Available list. Cleared on
    /// link / unlink so it never shows a stale row.
    var availableAccountsByConnection: [UUID: [PlaidAccount]] = [:]
    /// Connections with an in-flight "Check for new accounts" fetch — drives
    /// the button's spinner / disabled state.
    var checkingForNewAccounts: Set<UUID> = []
    /// Keychain access tokens (current env) with no matching `plaid_connection`
    /// row — a connection whose DB row was lost but whose Plaid Item (slot)
    /// survives. Recoverable without a new Link. Rebuilt with `connections`.
    var orphanedTokenTags: [String] = []
    /// Tags with an in-flight recover/forget — drives per-row spinner state.
    var recoveringTokenTags: Set<String> = []
    var errorMessage: String?
    /// True when the most recent error was a missing OAuth redirect URI, so the
    /// error surface can offer the one-tap setup guide instead of a raw string.
    var errorIsRedirectURI = false
    /// Drives the standalone OAuth setup guide. Auxiliary to `phase` — it can be
    /// opened from the error state or proactively from the empty state without
    /// disturbing an in-flight connect flow.
    var isShowingOAuthSetup = false
    /// True while a /link/token/get poll is in flight, so the waiting sheet can
    /// show a spinner on "Check Now".
    var isCheckingHostedCompletion = false
    var hasCredentials: Bool { keychain.hasCredentials }

    // Credentials sheet bindings
    var clientIDInput: String = ""
    var secretInput: String = ""
    var isSavingCredentials: Bool = false

    // Disconnect confirmation
    var pendingDisconnect: PlaidConnection?

    // Per-account unlink confirmation
    var pendingUnlink: LinkedAccountRow?

    // SwiftUI fires the sheet's binding-set(false) and FormSheet's own
    // didSave handler in undefined order when the mapping sheet closes
    // after a successful save. If the binding set runs first, the
    // "treat dismiss as cancel" branch would delete the just-saved
    // connection. Setting this flag in handleMappingSaved means the next
    // cancel call is treated as the post-save auto-dismiss and ignored.
    private var suppressNextMappingCancel: Bool = false

    // Retains the in-flight Hosted Link auth session (ASWebAuthenticationSession
    // wrapper) so it isn't deallocated mid-flow. Cleared when the flow finishes.
    private var hostedLinkAuthSession: HostedLinkAuthSession?

    // MARK: - Dependencies

    private let keychain: PlaidKeychainService
    private let api: PlaidAPIClient
    private let connectionsRepo: PlaidConnectionRepositoryProtocol
    private let linksRepo: PlaidAccountLinkRepositoryProtocol
    private let accountsRepo: AccountRepositoryProtocol
    private let transactionsRepo: TransactionRepositoryProtocol
    private let getConnections: GetPlaidConnectionsUseCase
    private let createConnection: CreatePlaidConnectionUseCase
    private let deleteConnection: DeletePlaidConnectionUseCase
    private let unlinkAccount: UnlinkPlaidAccountUseCase
    private let saveMapping: SavePlaidAccountMappingUseCase
    private let getAccounts: GetAccountsUseCase
    private let syncEngine: PlaidSyncEngine

    // The persistent device-scoped user identifier Plaid expects for
    // `client_user_id`. We don't have multi-user support in Cedar, so
    // any stable per-install string suffices.
    private static let clientUserIDKey = "cedar.plaid.client_user_id"

    init(container: DependencyContainer) {
        self.keychain = container.plaidKeychain
        self.api = container.plaidAPIClient
        self.connectionsRepo = container.plaidConnectionRepo
        self.linksRepo = container.plaidAccountLinkRepo
        self.accountsRepo = container.accountRepo
        self.transactionsRepo = container.transactionRepo
        self.getConnections = container.getPlaidConnections
        self.createConnection = container.createPlaidConnection
        self.deleteConnection = container.deletePlaidConnection
        self.unlinkAccount = container.unlinkPlaidAccount
        self.saveMapping = container.savePlaidAccountMapping
        self.getAccounts = container.getAccounts
        self.syncEngine = container.plaidSyncEngine

        refreshConnections()
    }

    // MARK: - Connections

    func refreshConnections() {
        connections = (try? getConnections.execute()) ?? []
        rebuildLinkedAccounts()
    }

    /// Resolves each connection's `plaid_account_link` rows into display rows,
    /// joining the linked Cedar account name. Cheap and synchronous — link
    /// counts are tiny — so it's fine to recompute on every refresh.
    private func rebuildLinkedAccounts() {
        let accountNamesById = Dictionary(
            ((try? accountsRepo.fetchAll()) ?? []).map { ($0.id, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
        var map: [UUID: [LinkedAccountRow]] = [:]
        var infoMap: [UUID: SyncedAccountInfo] = [:]
        for connection in connections {
            let links = (try? linksRepo.fetch(connectionId: connection.id)) ?? []
            map[connection.id] = links
                .sorted { $0.plaidAccountName.localizedCaseInsensitiveCompare($1.plaidAccountName) == .orderedAscending }
                .map { link in
                    LinkedAccountRow(
                        id: link.id,
                        connectionId: connection.id,
                        plaidAccountName: link.plaidAccountName,
                        detail: Self.linkDetail(for: link),
                        cedarAccountName: accountNamesById[link.cedarAccountId] ?? "Unlinked account"
                    )
                }
            for link in links where infoMap[link.cedarAccountId] == nil {
                // First link wins if a Cedar account is somehow mapped twice.
                infoMap[link.cedarAccountId] = SyncedAccountInfo(
                    linkId: link.id,
                    connectionId: connection.id,
                    institutionName: connection.institutionName,
                    plaidAccountName: link.plaidAccountName,
                    detail: Self.linkDetail(for: link)
                )
            }
        }
        linkedAccountsByConnection = map
        syncedAccountInfoByCedarId = infoMap

        // Tokens with no backing connection row = recoverable orphans.
        let liveTags = Set(connections.map(\.keychainTag))
        orphanedTokenTags = keychain.allAccessTokenTags().filter { !liveTags.contains($0) }
    }

    /// Sub-line for a linked account: account subtype, lightly humanized.
    private static func linkDetail(for link: PlaidAccountLink) -> String {
        let subtype = link.plaidAccountSubtype.replacingOccurrences(of: "_", with: " ")
        return subtype.isEmpty ? link.plaidAccountType.capitalized : subtype.capitalized
    }

    // MARK: - Flow entry

    /// Tap on "Set Up Bank Sync" — pops the credentials sheet with EMPTY
    /// inputs. Reading from Keychain to pre-fill would cost two ACL
    /// prompts on macOS Debug builds; instead the sheet's placeholder
    /// says "Saved — type to replace" when credentials exist, and an
    /// empty submission falls through to the saved values without touching
    /// the Keychain.
    func startFirstTimeSetup() {
        errorMessage = nil
        errorIsRedirectURI = false
        clientIDInput = ""
        secretInput = ""
        phase = .enteringCredentials
    }

    /// Tap on "Connect Another Institution" — credentials already exist
    /// by definition, so straight to Link.
    func startConnectAnother() {
        errorMessage = nil
        errorIsRedirectURI = false
        if hasCredentials {
            requestLinkToken()
        } else {
            phase = .enteringCredentials
        }
    }

    /// Save the credentials and proceed to Link. Three paths:
    ///   • Both fields empty AND credentials already saved → use the
    ///     saved values, skip any Keychain write (no ACL prompt).
    ///   • Both fields filled → save the new blob and proceed.
    ///   • Anything else (one filled, none filled with no saved creds) →
    ///     ask the user to complete the form.
    func saveCredentialsAndContinue() {
        errorMessage = nil
        errorIsRedirectURI = false
        let id = clientIDInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secretInput.trimmingCharacters(in: .whitespacesAndNewlines)

        if id.isEmpty && secret.isEmpty {
            guard hasCredentials else {
                errorMessage = "Enter both a Client ID and a Secret."
                return
            }
            // Re-using already-saved credentials — straight to Link.
            requestLinkToken()
            return
        }

        guard !id.isEmpty, !secret.isEmpty else {
            errorMessage = "Enter both a Client ID and a Secret."
            return
        }

        isSavingCredentials = true
        defer { isSavingCredentials = false }
        do {
            try keychain.saveCredentials(PlaidCredentials(clientID: id, secret: secret))
            requestLinkToken()
        } catch {
            // Surface the underlying reason — Keychain failures are almost
            // always entitlement / signing issues, and the OSStatus is the
            // only useful clue.
            errorMessage = "Could not save credentials to Keychain: \(error.localizedDescription)"
        }
    }

    func cancelCredentials() {
        phase = .idle
        clientIDInput = ""
        secretInput = ""
    }

    // MARK: - Link

    private func requestLinkToken() {
        phase = .requestingLinkToken
        let userID = Self.clientUserID()
        Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await api.createLinkToken(clientUserID: userID)
                await MainActor.run {
                    guard let urlString = response.hosted_link_url,
                          let url = URL(string: urlString) else {
                        self.errorMessage = "Plaid did not return a hosted Link URL."
                        self.phase = .idle
                        return
                    }
                    self.startHostedLinkAuth(url: url, linkToken: response.link_token)
                }
            } catch let apiErr as PlaidAPIError {
                await MainActor.run {
                    // Plaid returns invalid credentials as HTTP 400 with
                    // INVALID_API_KEYS, not 401. When that's the failure
                    // mode, drop back to the credentials sheet pre-filled
                    // so the user can fix the keys without re-typing.
                    let isCredFail = apiErr.isInvalidCredentials
                    // An unregistered redirect URI is rejected here, at token
                    // creation. Flag it so the error surface offers the OAuth
                    // setup guide rather than a raw Plaid message.
                    self.errorIsRedirectURI = apiErr.isInvalidRedirectURI
                    if self.errorIsRedirectURI {
                        self.errorMessage = "Add the OAuth redirect URI to your Plaid dashboard before connecting OAuth banks like Chase."
                    } else {
                        self.errorMessage = isCredFail
                            ? (apiErr.errorDescription ?? "Invalid Client ID or Secret.")
                            : (apiErr.errorDescription ?? "Could not start Plaid Link.")
                    }
                    if isCredFail {
                        // Don't pre-fill the inputs — reading from
                        // Keychain would re-prompt ACL. The placeholder
                        // already says "Saved", and the user can blow
                        // away the saved values by typing new ones.
                        self.clientIDInput = ""
                        self.secretInput = ""
                        self.phase = .enteringCredentials
                    } else {
                        self.phase = .idle
                    }
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                    self.phase = .idle
                }
            }
        }
    }

    /// Presents the Hosted Link URL in ASWebAuthenticationSession — real Safari,
    /// one continuous browser context (so the Chase → oauth.html bounce resumes
    /// and shows accounts), returning to the app via the `cedar://` completion
    /// callback. Falls back to opening the URL in the default browser + the
    /// polling waiting sheet if the auth session can't be presented.
    private func startHostedLinkAuth(url: URL, linkToken: String) {
        let authSession = HostedLinkAuthSession()
        let started = authSession.start(
            url: url,
            callbackScheme: PlaidOAuth.callbackScheme
        ) { [weak self] callbackURL in
            self?.handleAuthSessionFinished(callbackURL: callbackURL, linkToken: linkToken)
        }
        if started {
            hostedLinkAuthSession = authSession
            phase = .authenticating(linkToken: linkToken)
        } else {
            // Couldn't present the secure session — degrade to the previous
            // behaviour: open in the default browser and poll for the result.
            NSWorkspace.shared.open(url)
            phase = .awaitingHostedCompletion(linkToken: linkToken)
        }
    }

    /// Called when the auth session finishes — the `cedar://` callback fired
    /// (`callbackURL` non-nil) or the user dismissed it (nil). Poll once for the
    /// public token: a callback means it's ready, and even a manual dismiss can
    /// follow a completed Link. If nothing's ready yet, a fired callback hands
    /// off to the fallback waiting sheet (Plaid can lag a beat recording the
    /// Item); a plain dismiss returns to idle.
    private func handleAuthSessionFinished(callbackURL: URL?, linkToken: String) {
        hostedLinkAuthSession = nil
        guard case .authenticating = phase else { return }
        isCheckingHostedCompletion = true
        Task { [weak self] in
            guard let self else { return }
            let outcome = try? await self.api.getLinkTokenResult(linkToken: linkToken)
            await MainActor.run {
                self.isCheckingHostedCompletion = false
                guard case .authenticating = self.phase else { return }
                switch outcome {
                case .success(let publicToken, let institutionId, let institutionName):
                    self.handleLinkSuccess(
                        publicToken: publicToken,
                        institutionId: institutionId,
                        institutionName: institutionName
                    )
                case .failed(let message):
                    if let message { self.errorMessage = message }
                    self.phase = .idle
                case .pending, .none:
                    if callbackURL != nil {
                        // Completed but not yet recorded — let the waiting sheet
                        // keep polling until Plaid catches up.
                        self.phase = .awaitingHostedCompletion(linkToken: linkToken)
                    } else {
                        // Dismissed without completing.
                        self.phase = .idle
                    }
                }
            }
        }
    }

    func cancelHostedLink() {
        hostedLinkAuthSession?.cancel()
        hostedLinkAuthSession = nil
        phase = .idle
        isCheckingHostedCompletion = false
    }

    /// Polls the Hosted Link session for a result. Called when the waiting
    /// sheet appears, when Cedar regains focus (the user returning from the
    /// browser), on a periodic tick, and from the manual "Check Now" button.
    /// A no-op unless we're actually waiting. On success it advances the flow;
    /// on a recorded exit it stops and surfaces the reason; on a still-running
    /// session or a transient poll error it stays put so a blip doesn't kick
    /// the user out of the flow.
    func pollHostedCompletion() {
        guard case .awaitingHostedCompletion(let linkToken) = phase else { return }
        guard !isCheckingHostedCompletion else { return }
        isCheckingHostedCompletion = true
        Task { [weak self] in
            guard let self else { return }
            let outcome = try? await api.getLinkTokenResult(linkToken: linkToken)
            await MainActor.run {
                self.isCheckingHostedCompletion = false
                // Guard again — the user may have cancelled mid-poll.
                guard case .awaitingHostedCompletion = self.phase else { return }
                switch outcome {
                case .success(let publicToken, let institutionId, let institutionName):
                    self.handleLinkSuccess(
                        publicToken: publicToken,
                        institutionId: institutionId,
                        institutionName: institutionName
                    )
                case .failed(let message):
                    // The browser session ended without linking. Stop the poll
                    // and drop back to idle; surface a reason if Plaid gave one
                    // (a plain user cancel carries none).
                    if let message { self.errorMessage = message }
                    self.phase = .idle
                case .pending, .none:
                    // Still running, or a transient poll error — keep waiting.
                    return
                }
            }
        }
    }

    /// Called once a Hosted Link session yields a public token.
    func handleLinkSuccess(publicToken: String, institutionId: String?, institutionName: String?) {
        phase = .exchangingPublicToken
        Task { [weak self] in
            guard let self else { return }
            do {
                let exchange = try await api.exchangePublicToken(publicToken)
                // Persist access token in Keychain, then create the
                // plaid_connection row so the rest of the app can see it.
                let connectionId = UUID()
                let tag = PlaidKeychainService.keychainTag(forConnectionID: connectionId)
                try keychain.saveAccessToken(exchange.access_token, keychainTag: tag)

                let connection = try createConnection.execute(
                    .init(
                        id: connectionId,
                        institutionId: institutionId ?? exchange.item_id,
                        institutionName: institutionName ?? "Bank",
                        keychainTag: tag
                    )
                )

                // Fetch accounts to drive the mapping sheet.
                await MainActor.run {
                    self.phase = .fetchingAccounts(connectionId: connection.id)
                }
                let accountsResponse = try await api.getAccounts(accessToken: exchange.access_token)

                await MainActor.run {
                    self.phase = .mappingAccounts(
                        MappingPayload(
                            connectionId: connection.id,
                            institutionName: institutionName ?? "Bank",
                            plaidAccounts: accountsResponse.accounts
                        )
                    )
                }
            } catch let apiErr as PlaidAPIError {
                await MainActor.run {
                    self.errorMessage = apiErr.errorDescription
                    self.phase = .idle
                    self.refreshConnections()
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                    self.phase = .idle
                    self.refreshConnections()
                }
            }
        }
    }

    /// Opens the standalone OAuth setup guide (copyable redirect URI + steps).
    /// Reachable from the redirect-URI error or proactively from the empty
    /// state, so users hit the instructions before the error rather than after.
    func showOAuthSetup() {
        isShowingOAuthSetup = true
    }

    func dismissOAuthSetup() {
        isShowingOAuthSetup = false
    }

    // MARK: - Mapping

    func makeMappingViewModel(payload: MappingPayload) -> PlaidAccountMappingViewModel {
        let existing = (try? accountsRepo.fetchAll()) ?? []
        return PlaidAccountMappingViewModel(
            connectionId: payload.connectionId,
            institutionName: payload.institutionName,
            plaidAccounts: payload.plaidAccounts,
            existingAccounts: existing,
            saveMapping: saveMapping
        )
    }

    func handleMappingSaved(connectionId: UUID, createdAccounts: [Account]) {
        // Set BEFORE transitioning phase — if SwiftUI fires the sheet's
        // binding-set(false) before this method completes, the flag is
        // already up and the cancel path will no-op.
        suppressNextMappingCancel = true
        phase = .syncing(connectionId: connectionId)
        // The just-linked account(s) leave the Available list; force a re-check
        // for anything still unmapped rather than showing a stale row.
        availableAccountsByConnection[connectionId] = nil
        refreshConnections()
        // Snapshot each new account's seeded opening balance before sync
        // overwrites it. SavePlaidAccountMapping already wrote this SIGNED
        // (negative for debts), so it is the signed live-balance target the
        // reconcile should hit — pass it straight through, no re-signing.
        let targets: [(id: UUID, signedTarget: Decimal)] = createdAccounts.map {
            (id: $0.id, signedTarget: $0.openingBalance)
        }
        Task { [weak self] in
            guard let self else { return }
            if let connection = self.connections.first(where: { $0.id == connectionId }) {
                _ = await self.syncEngine.sync(connection: connection)
            }
            // Now that 24mo of history is in the ledger, adjust each new
            // account's openingBalance so its live balance equals what
            // Plaid reported on the mapping card.
            for target in targets {
                self.reconcileNewAccountBalance(
                    accountId: target.id,
                    signedTarget: target.signedTarget
                )
            }
            await MainActor.run {
                self.phase = .idle
                self.refreshConnections()
            }
        }
    }

    /// Adjusts a newly-mapped account's `openingBalance` so that
    /// `openingBalance + sum(plaid-imported transactions) == signedTarget`,
    /// which matches the live balance the user saw on the mapping card.
    ///
    /// `signedTarget` is the *signed* live balance in Cedar's ledger —
    /// negative for debts (credit cards, mapped loans). Callers own the sign:
    /// the mapping seed is already signed, and the manual Reconcile path signs
    /// the raw Plaid balance before calling. Re-signing here would double-flip
    /// debts back to positive.
    ///
    /// Only Plaid-imported transactions are summed — any manual entries the
    /// user added in the meantime are their own input and should not be eaten
    /// by reconciliation.
    private func reconcileNewAccountBalance(accountId: UUID, signedTarget: Decimal) {
        do {
            guard var account = try accountsRepo.fetch(id: accountId) else { return }
            let all = try transactionsRepo.fetchAll(
                filter: TransactionFilter(accountId: accountId)
            )
            let plaidSum = all
                .filter { $0.importSource == "plaid" }
                .reduce(Decimal.zero) { $0 + $1.amount }
            account.openingBalance = signedTarget - plaidSum
            try accountsRepo.save(account)
        } catch {
            // Best-effort: if the adjustment fails the user can fix the
            // opening balance manually from the Edit Account form.
            #if DEBUG
            print("[BankSync] reconcile failed for \(accountId): \(error)")
            #endif
        }
    }

    func handleMappingCancelled() {
        // Distinguish a real user cancel from the post-save auto-dismiss.
        // handleMappingSaved raises suppressNextMappingCancel as it fires
        // — if we see that flag, this is the noise and we drop it.
        if suppressNextMappingCancel {
            suppressNextMappingCancel = false
            return
        }
        guard case .mappingAccounts(let payload) = phase else {
            phase = .idle
            refreshConnections()
            return
        }
        // Relink into an existing connection: it owns other live links, so a
        // cancel must never delete it — just drop back to idle.
        guard payload.deletesConnectionOnCancel else {
            phase = .idle
            refreshConnections()
            return
        }
        // The mapping sheet auto-dismisses on save (FormSheet reacts to
        // `didSave`), and SwiftUI can fire that dismissal's binding-set(false)
        // BEFORE handleMappingSaved runs and raises the suppress flag. A
        // phase/flag check alone therefore races and can delete a just-saved
        // connection. SavePlaidAccountMapping persists the account links
        // synchronously before `didSave` flips, so their presence is the
        // durable proof the user confirmed — never delete when they exist.
        let wasSaved = !(((try? linksRepo.fetch(connectionId: payload.connectionId)) ?? []).isEmpty)
        guard !wasSaved else {
            // Saved after all — leave the phase for handleMappingSaved to
            // advance into sync. Dropping the delete is the whole fix.
            return
        }
        // Real cancel — bail without leaving an orphan connection: the user
        // can re-Link later, and the access token will be re-issued by Plaid.
        try? deleteConnection.execute(.init(id: payload.connectionId))
        phase = .idle
        refreshConnections()
    }

    // MARK: - Sync

    func syncNow(connection: PlaidConnection) {
        Task { [weak self] in
            guard let self else { return }
            _ = await self.syncEngine.sync(connection: connection)
            await MainActor.run { self.refreshConnections() }
        }
    }

    func syncAllOnLaunch() {
        // Fire and forget — UI continues to render whatever state we have.
        Task { [weak self] in
            guard let self else { return }
            _ = await self.syncEngine.syncAll()
            await MainActor.run { self.refreshConnections() }
        }
    }

    // MARK: - Reconcile balances

    /// Fetches the connection's current Plaid balances and rewrites each
    /// linked account's `openingBalance` so its live balance equals what
    /// Plaid reports right now. Useful for: (a) accounts that were
    /// originally created before the openingBalance-from-Plaid fix landed
    /// and (b) drift correction when Plaid retroactively adjusts older
    /// transactions.
    ///
    /// Note: this also rewrites openingBalance for accounts that were
    /// originally "link to existing" mappings — the user opted in by
    /// tapping Reconcile, so the previous opening balance is intentionally
    /// overwritten. If they want to preserve a manual opening balance,
    /// don't use Reconcile on that connection.
    func reconcileBalances(connection: PlaidConnection) {
        Task { [weak self] in
            guard let self else { return }
            await self.performReconciliation(connection: connection)
            await MainActor.run { self.refreshConnections() }
        }
    }

    private func performReconciliation(connection: PlaidConnection) async {
        // Reuse syncStatus so the existing row spinner / status dot reads
        // correctly during reconciliation — no parallel UI state needed.
        var working = connection
        working.syncStatus = .syncing
        working.lastErrorMessage = nil
        try? connectionsRepo.save(working)

        guard let accessToken = keychain.getAccessToken(keychainTag: connection.keychainTag) else {
            working.syncStatus = .error
            working.lastErrorMessage = "Missing access token in Keychain"
            try? connectionsRepo.save(working)
            return
        }

        do {
            let response = try await api.getAccounts(accessToken: accessToken)
            let links = try linksRepo.fetch(connectionId: connection.id)
            for plaidAccount in response.accounts {
                guard let link = links.first(where: { $0.plaidAccountId == plaidAccount.account_id }),
                      let rawBalance = plaidAccount.balances.current,
                      let account = try? accountsRepo.fetch(id: link.cedarAccountId)
                else { continue }
                // Plaid reports a debt's balance as a positive "amount owed";
                // sign it negative for credit-type accounts so the reconcile
                // hits the correct signed live balance.
                let plaidBalance = Self.decimalFromDouble(rawBalance)
                let signedTarget = account.type == .credit ? -plaidBalance : plaidBalance
                reconcileNewAccountBalance(
                    accountId: link.cedarAccountId,
                    signedTarget: signedTarget
                )
            }
            working.syncStatus = .idle
            working.lastErrorMessage = nil
            working.lastSyncedAt = Date()
            try? connectionsRepo.save(working)
        } catch let apiErr as PlaidAPIError {
            working.syncStatus = .error
            working.lastErrorMessage = apiErr.errorDescription
            try? connectionsRepo.save(working)
        } catch {
            working.syncStatus = .error
            working.lastErrorMessage = error.localizedDescription
            try? connectionsRepo.save(working)
        }
    }

    /// Round-trip a Plaid double through a 2dp string to avoid binary-FP
    /// noise (12.34 → 12.3399999…). Mirrors PlaidSyncEngine.
    private static func decimalFromDouble(_ d: Double) -> Decimal {
        Decimal(string: String(format: "%.2f", d)) ?? Decimal(d)
    }

    // MARK: - Disconnect

    func requestDisconnect(_ connection: PlaidConnection) {
        pendingDisconnect = connection
    }

    func confirmDisconnect() {
        guard let connection = pendingDisconnect else { return }
        // Snapshot before clearing so the async task can use it after the
        // alert binding flips and the original `pendingDisconnect` is nil.
        let target = connection
        pendingDisconnect = nil
        errorMessage = nil
        errorIsRedirectURI = false
        Task { [weak self] in
            guard let self else { return }
            // Best-effort: tell Plaid to remove the Item so it stops
            // counting against the BYOK Trial quota. Read the access
            // token BEFORE local cleanup runs (deleteConnection wipes it
            // from Keychain). Failures here are tolerated — user-intent
            // is to disconnect, and a network blip shouldn't strand them.
            if let token = self.keychain.getAccessToken(keychainTag: target.keychainTag) {
                try? await self.api.removeItem(accessToken: token)
            }
            do {
                try self.deleteConnection.execute(.init(id: target.id))
            } catch {
                await MainActor.run {
                    self.errorMessage = "Could not disconnect: \(error.localizedDescription)"
                }
            }
            await MainActor.run {
                self.refreshConnections()
            }
        }
    }

    func cancelDisconnect() {
        pendingDisconnect = nil
    }

    // MARK: - Per-account unlink

    func requestUnlink(_ row: LinkedAccountRow) {
        pendingUnlink = row
    }

    /// Per-account unlink driven from the Accounts screen's synced badge.
    /// Resolves the Cedar account back to its link and reuses the same
    /// confirmation alert + `confirmUnlink` path as Manage Accounts.
    func requestUnlinkForAccount(cedarAccountId: UUID) {
        guard let info = syncedAccountInfoByCedarId[cedarAccountId] else { return }
        pendingUnlink = LinkedAccountRow(
            id: info.linkId,
            connectionId: info.connectionId,
            plaidAccountName: info.plaidAccountName,
            detail: info.detail,
            cedarAccountName: ""    // unused by the unlink alert / confirm path
        )
    }

    func confirmUnlink() {
        guard let row = pendingUnlink else { return }
        pendingUnlink = nil
        errorMessage = nil
        errorIsRedirectURI = false
        do {
            try unlinkAccount.execute(.init(linkId: row.id))
        } catch {
            errorMessage = "Could not unlink account: \(error.localizedDescription)"
        }
        // The links set changed; any cached Available list is now stale.
        availableAccountsByConnection[row.connectionId] = nil
        refreshConnections()
    }

    func cancelUnlink() {
        pendingUnlink = nil
    }

    // MARK: - Relink / available accounts

    /// On-demand fetch of the institution's accounts, diffed against existing
    /// links so Manage Accounts can list the ones not yet mapped (newly opened
    /// at the bank, or previously unlinked). No network call happens on screen
    /// open — only when the user taps "Check for new accounts".
    func checkForNewAccounts(connection: PlaidConnection) {
        guard !checkingForNewAccounts.contains(connection.id) else { return }
        checkingForNewAccounts.insert(connection.id)
        errorMessage = nil
        errorIsRedirectURI = false
        Task { [weak self] in
            await self?.performCheckForNewAccounts(connection: connection)
        }
    }

    private func performCheckForNewAccounts(connection: PlaidConnection) async {
        defer { checkingForNewAccounts.remove(connection.id) }
        guard let token = keychain.getAccessToken(keychainTag: connection.keychainTag) else {
            errorMessage = "Missing access token in Keychain"
            return
        }
        do {
            let response = try await api.getAccounts(accessToken: token)
            let linked = Set(((try? linksRepo.fetch(connectionId: connection.id)) ?? []).map(\.plaidAccountId))
            availableAccountsByConnection[connection.id] = response.accounts
                .filter { !linked.contains($0.account_id) }
        } catch let apiErr as PlaidAPIError {
            errorMessage = apiErr.errorDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Link one previously-unmapped Plaid account by reusing the mapping sheet
    /// with a single row. `deletesConnectionOnCancel: false` keeps the existing
    /// connection intact if the user backs out. Choosing "link to existing" in
    /// the sheet re-attaches a previously-unlinked Cedar account, reconnecting
    /// its history.
    func linkAvailableAccount(connection: PlaidConnection, plaidAccount: PlaidAccount) {
        errorMessage = nil
        errorIsRedirectURI = false
        phase = .mappingAccounts(
            MappingPayload(
                connectionId: connection.id,
                institutionName: connection.institutionName,
                plaidAccounts: [plaidAccount],
                deletesConnectionOnCancel: false
            )
        )
    }

    // MARK: - Recover orphaned connection

    /// Rebuilds a `plaid_connection` whose DB row was lost but whose Keychain
    /// access token (Plaid Item) survives — no new Plaid Link, so no slot is
    /// consumed. Re-fetches the institution's accounts, recreates the row
    /// pointing at the existing token, auto-links Plaid accounts to existing
    /// Cedar accounts with matching names, then syncs + reconciles balances.
    /// Plaid accounts with no name match are left in the Available list.
    func recoverConnection(keychainTag: String) {
        guard !recoveringTokenTags.contains(keychainTag) else { return }
        guard let connectionId = PlaidKeychainService.connectionID(fromTag: keychainTag) else {
            errorMessage = "Could not read the saved connection id."
            return
        }
        guard let token = keychain.getAccessToken(keychainTag: keychainTag) else {
            errorMessage = "Could not read the saved access token."
            return
        }
        recoveringTokenTags.insert(keychainTag)
        errorMessage = nil
        errorIsRedirectURI = false
        Task { [weak self] in
            await self?.performRecovery(connectionId: connectionId, keychainTag: keychainTag, token: token)
        }
    }

    private func performRecovery(connectionId: UUID, keychainTag: String, token: String) async {
        defer { recoveringTokenTags.remove(keychainTag) }
        do {
            let response = try await api.getAccounts(accessToken: token)
            let institutionId = response.item.institution_id ?? response.item.item_id
            let name = await api.institutionName(institutionId: institutionId) ?? "Recovered Bank"

            let connection = try createConnection.execute(
                .init(id: connectionId, institutionId: institutionId, institutionName: name, keychainTag: keychainTag)
            )

            // Auto-link by exact (case-insensitive) name. Unmatched Plaid
            // accounts go to Available rather than creating duplicates.
            let existing = (try? accountsRepo.fetchAll()) ?? []
            let idByName = Dictionary(existing.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { first, _ in first })
            var items: [SavePlaidAccountMappingUseCase.Item] = []
            var unmatched: [PlaidAccount] = []
            for acct in response.accounts {
                if let cedarId = idByName[acct.name.lowercased()] {
                    items.append(.init(
                        plaidAccountId: acct.account_id,
                        plaidAccountName: acct.name,
                        plaidAccountType: acct.type,
                        plaidAccountSubtype: acct.subtype ?? "",
                        target: .existing(cedarId)
                    ))
                } else {
                    unmatched.append(acct)
                }
            }
            if !items.isEmpty {
                _ = try saveMapping.execute(.init(connectionId: connection.id, items: items))
            }
            availableAccountsByConnection[connection.id] = unmatched

            // Pull history, then reconcile each linked account to its live
            // Plaid balance using the balances we already fetched (avoids a
            // second /accounts/get and never rewrites the just-set cursor).
            _ = await syncEngine.sync(connection: connection)
            let linkedNames = Set(items.map { $0.plaidAccountName.lowercased() })
            for acct in response.accounts where linkedNames.contains(acct.name.lowercased()) {
                guard let cedarId = idByName[acct.name.lowercased()],
                      let raw = acct.balances.current,
                      let account = try? accountsRepo.fetch(id: cedarId)
                else { continue }
                let plaidBalance = Self.decimalFromDouble(raw)
                let signedTarget = account.type == .credit ? -plaidBalance : plaidBalance
                reconcileNewAccountBalance(accountId: cedarId, signedTarget: signedTarget)
            }
            refreshConnections()
        } catch let apiErr as PlaidAPIError {
            // Wrong-environment / revoked tokens surface a clear Plaid message
            // ("…access token is for the wrong Plaid environment…"); pass it
            // through so the user knows to Forget rather than retry.
            errorMessage = apiErr.errorDescription ?? "Could not recover this connection."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Drops a saved token that can't be recovered (dead or wrong-environment).
    /// Best-effort `/item/remove` first so a still-live Item stops counting
    /// against the Plaid slot quota, then deletes the local Keychain item.
    func forgetOrphanedToken(keychainTag: String) {
        guard !recoveringTokenTags.contains(keychainTag) else { return }
        recoveringTokenTags.insert(keychainTag)
        errorMessage = nil
        errorIsRedirectURI = false
        Task { [weak self] in
            guard let self else { return }
            if let token = self.keychain.getAccessToken(keychainTag: keychainTag) {
                try? await self.api.removeItem(accessToken: token)
            }
            self.keychain.deleteAccessToken(keychainTag: keychainTag)
            self.recoveringTokenTags.remove(keychainTag)
            self.refreshConnections()
        }
    }

    // MARK: - Helpers

    private static func clientUserID() -> String {
        if let existing = UserDefaults.standard.string(forKey: clientUserIDKey),
           !existing.isEmpty
        {
            return existing
        }
        let fresh = UUID().uuidString
        UserDefaults.standard.set(fresh, forKey: clientUserIDKey)
        return fresh
    }
}

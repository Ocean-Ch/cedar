import SwiftUI

// MARK: - BankSyncCoordinator
// Drives the Settings → Bank Sync user flow as a small state machine. The
// SettingsView observes `phase` and presents whichever sheet/alert that
// phase corresponds to (credentials → Link → mapping). The coordinator
// also owns the in-flight sync state surfaced as per-connection rows so
// the Settings card can render without per-row VM gymnastics.
//
// Plaid flow has three distinct entry points:
//   • First-time setup — "Set Up Bank Sync" → credentials → Link → mapping
//   • Connect another  — "Connect Another"  → Link → mapping
//   • Link a brokerage — "Link a Brokerage" → Link (investments) → mapping
//   • Add an account   — "Add a new account" on a connection → update-mode
//                        Link (existing Item, no new slot) → re-check accounts
//
// The first two converge on the same new-Item Link step; only the credentials
// step is gated on whether the user has saved Plaid keys. The third reuses the
// same Hosted Link session but in update mode: it grants Cedar a newly-opened
// account on the existing Item rather than adding one, so it skips the
// public-token exchange and just re-lists the connection's accounts to map.
// Link itself runs through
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
        /// When this account was linked. A freshly linked account legitimately
        /// has an empty ledger for a while — Plaid re-runs its transaction
        /// pull when an Item's account selection changes, and the history only
        /// arrives on a later sync. Lets the UI say "still arriving" instead
        /// of showing a bare "no transactions".
        let linkedAt: Date
        /// The balance the bank reported at the last sync, signed like
        /// Cedar's (debts negative), and when. Nil until a sync stamps it.
        let bankBalance: Decimal?
        let bankBalanceAt: Date?
    }

    /// What the last Reconcile on a connection did, so the UI can say so
    /// rather than finishing silently. Superseded by the next sync.
    struct ReconcileNote: Equatable {
        let at: Date
        /// Ledger accounts whose balance moved, with how far (signed).
        let adjusted: [(accountId: UUID, name: String, change: Decimal, currency: String)]
        /// Ledger accounts reconciled in all, moved or not.
        let accountCount: Int

        static func == (lhs: ReconcileNote, rhs: ReconcileNote) -> Bool {
            lhs.at == rhs.at && lhs.accountCount == rhs.accountCount
                && lhs.adjusted.map(\.accountId) == rhs.adjusted.map(\.accountId)
                && lhs.adjusted.map(\.change) == rhs.adjusted.map(\.change)
        }

        /// One sentence for the connection row: what changed, or that
        /// nothing needed to.
        func summary(institutionName: String) -> String {
            if adjusted.isEmpty {
                return accountCount == 1
                    ? "Reconciled — already matched \(institutionName)"
                    : "Reconciled — all \(accountCount) accounts already matched \(institutionName)"
            }
            if adjusted.count == 1, let only = adjusted.first {
                return "Reconciled — moved \(only.name) by \(Self.signed(only.change, only.currency)) to match \(institutionName)"
            }
            return "Reconciled — moved \(adjusted.count) balances to match \(institutionName)"
        }

        static func signed(_ amount: Decimal, _ currency: String) -> String {
            let magnitude = MoneyFormat.single(abs(amount), currency: currency)
            return amount < 0 ? "−\(magnitude)" : "+\(magnitude)"
        }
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
    /// Connection id → what its last Reconcile did (see `ReconcileNote`).
    var reconcileNotes: [UUID: ReconcileNote] = [:]
    /// Connections with a Reconcile in flight.
    var reconcilingConnectionIds: Set<UUID> = []
    /// Connections whose every linked account is market-valued (a
    /// brokerage): their balances are the brokerage's own figures, so
    /// Reconcile has nothing to do there and isn't offered.
    var marketValuedConnections: Set<UUID> = []
    /// Per-connection Plaid accounts that exist at the institution but have no
    /// `plaid_account_link` yet — refreshed when Manage Accounts is expanded,
    /// after a sync, and after a relink; consumed by the Available list.
    /// Cleared on link / unlink so it never shows a stale row.
    var availableAccountsByConnection: [UUID: [PlaidAccount]] = [:]
    /// Connections with an in-flight Available-accounts refresh — drives the
    /// spinner beside the "Available" subheading in Manage Accounts.
    var checkingForNewAccounts: Set<UUID> = []
    /// The connection currently being re-authorized in Plaid update mode (the
    /// "Add a new account" relink). Drives that button's spinner and — during
    /// the shared Hosted Link phases — routes completion to the relink handler
    /// instead of the new-Item add path, so no second Item (Plaid slot) is
    /// created. Nil whenever no relink is in flight.
    var relinkingConnectionId: UUID?
    /// Keychain access tokens (current env) with no matching `plaid_connection`
    /// row — a connection whose DB row was lost but whose Plaid Item (slot)
    /// survives. Recoverable without a new Link. Rebuilt with `connections`.
    var orphanedTokenTags: [String] = []
    /// Tags with an in-flight recover/forget — drives per-row spinner state.
    var recoveringTokenTags: Set<String> = []
    var errorMessage: String?
    /// Drives the standalone Plaid setup guide. Auxiliary to `phase` — it can be
    /// opened proactively from the empty state without disturbing an in-flight
    /// connect flow.
    var isShowingPlaidSetup = false
    /// True while a /link/token/get poll is in flight, so the waiting sheet can
    /// show a spinner on "Check Now".
    var isCheckingHostedCompletion = false
    var hasCredentials: Bool { keychain.hasCredentials }

    /// The product a *new* Item will be created for. Set by the entry point
    /// ("Connect Another" vs "Link a Brokerage") and read when the link token
    /// is requested — which may be one hop later, after the credentials sheet.
    private var pendingLinkProduct: PlaidProduct = .transactions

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

    // Guards against overlapping full-sync passes — launch racing app-foreground,
    // or a manual "Sync Now" landing on top of an auto one.
    private var isSyncingAllConnections = false

    /// Minimum gap between *automatic* full syncs (launch + app-foreground).
    /// Manual "Sync Now" ignores it. Transactions don't move minute-to-minute,
    /// so re-hitting Plaid on every window focus would just waste calls.
    private static let autoSyncMinInterval: TimeInterval = 15 * 60

    // MARK: - Dependencies

    private let keychain: PlaidKeychainService
    private let api: PlaidAPIClient
    private let connectionsRepo: PlaidConnectionRepositoryProtocol
    private let linksRepo: PlaidAccountLinkRepositoryProtocol
    private let accountsRepo: AccountRepositoryProtocol
    private let valueSnapshotsRepo: AccountValueSnapshotRepositoryProtocol
    private let transactionsRepo: TransactionRepositoryProtocol
    private let getConnections: GetPlaidConnectionsUseCase
    private let createConnection: CreatePlaidConnectionUseCase
    private let deleteConnection: DeletePlaidConnectionUseCase
    private let unlinkAccount: UnlinkPlaidAccountUseCase
    private let resetCursor: ResetPlaidConnectionCursorUseCase
    private let saveMapping: SavePlaidAccountMappingUseCase
    private let getAccounts: GetAccountsUseCase
    private let syncEngine: PlaidSyncEngine
    private let suggestCategories: SuggestCategoriesUseCase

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
        self.valueSnapshotsRepo = container.accountValueSnapshotRepo
        self.transactionsRepo = container.transactionRepo
        self.getConnections = container.getPlaidConnections
        self.createConnection = container.createPlaidConnection
        self.deleteConnection = container.deletePlaidConnection
        self.unlinkAccount = container.unlinkPlaidAccount
        self.resetCursor = container.resetPlaidConnectionCursor
        self.saveMapping = container.savePlaidAccountMapping
        self.getAccounts = container.getAccounts
        self.syncEngine = container.plaidSyncEngine
        self.suggestCategories = container.suggestCategories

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
                    detail: Self.linkDetail(for: link),
                    linkedAt: link.createdAt,
                    bankBalance: link.lastKnownBalance,
                    bankBalanceAt: link.lastBalanceSyncAt
                )
            }
        }
        linkedAccountsByConnection = map
        syncedAccountInfoByCedarId = infoMap

        let marketValued = Set(((try? valueSnapshotsRepo.fetchAll()) ?? []).map(\.accountId))
        let accountIdsByConnection = Dictionary(grouping: infoMap, by: { $0.value.connectionId })
            .mapValues { $0.map(\.key) }
        marketValuedConnections = Set(accountIdsByConnection.compactMap { connectionId, ids in
            !ids.isEmpty && ids.allSatisfy(marketValued.contains) ? connectionId : nil
        })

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
        pendingLinkProduct = .transactions
        clientIDInput = ""
        secretInput = ""
        phase = .enteringCredentials
    }

    /// Tap on "Connect Another Institution" — credentials already exist
    /// by definition, so straight to Link.
    func startConnectAnother() {
        startNewItemLink(product: .transactions)
    }

    /// Tap on "Link a Brokerage" — the same new-Item Link, created for
    /// Plaid Investments instead of Transactions, so brokerage accounts
    /// (Fidelity, Schwab…) are offered and synced as holdings + market value.
    /// Uses one Plaid Item slot like any new connection.
    func startConnectBrokerage() {
        startNewItemLink(product: .investments)
    }

    private func startNewItemLink(product: PlaidProduct) {
        errorMessage = nil
        pendingLinkProduct = product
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

    /// Requests a Hosted Link token and presents the auth session. Pass
    /// `relinkAccessToken` to open Link in update mode against an existing Item
    /// (the "Add a new account" flow) — `relinkingConnectionId` is expected to
    /// already be set by the caller so completion routes to the relink handler.
    private func requestLinkToken(relinkAccessToken: String? = nil) {
        phase = .requestingLinkToken
        let userID = Self.clientUserID()
        Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await api.createLinkToken(
                    clientUserID: userID,
                    accessToken: relinkAccessToken,
                    product: self.pendingLinkProduct
                )
                await MainActor.run {
                    guard let urlString = response.hosted_link_url,
                          let url = URL(string: urlString) else {
                        self.errorMessage = "Plaid did not return a hosted Link URL."
                        self.phase = .idle
                        self.relinkingConnectionId = nil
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
                    self.errorMessage = isCredFail
                        ? (apiErr.errorDescription ?? "Invalid Client ID or Secret.")
                        : (apiErr.errorDescription ?? "Could not start Plaid Link.")
                    self.relinkingConnectionId = nil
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
                    self.relinkingConnectionId = nil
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
            Platform.open(url)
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
                // Update-mode relink: there is no public token to exchange and
                // no new Item. Hand off to the relink handler, which re-lists
                // the connection's accounts so a newly granted one can be
                // mapped (the fired completion redirect is the "done" signal
                // even if Plaid hasn't recorded the session result yet).
                if let relinkId = self.relinkingConnectionId {
                    self.completeRelink(
                        connectionId: relinkId,
                        outcome: outcome,
                        callbackFired: callbackURL != nil
                    )
                    return
                }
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
        relinkingConnectionId = nil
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
                // Relink fallback (auth session couldn't be presented, so we're
                // polling the browser flow). No completion redirect reaches us
                // here, so act only on a recorded result — keep waiting on
                // pending rather than assuming completion.
                if let relinkId = self.relinkingConnectionId {
                    self.completeRelink(connectionId: relinkId, outcome: outcome, callbackFired: false)
                    return
                }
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

    /// Opens the standalone Plaid setup guide (create account → keys → paste).
    /// Reachable proactively from the empty state so users hit the instructions
    /// before running into a connect error.
    func showPlaidSetup() {
        isShowingPlaidSetup = true
    }

    func dismissPlaidSetup() {
        isShowingPlaidSetup = false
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
            // Plaid reported on the mapping card. (The balance math lives on
            // the engine so the Reconcile path and this one can't diverge.)
            for target in targets {
                self.syncEngine.reconcileAccountBalance(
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
            await MainActor.run {
                try? self.suggestCategories.execute()
                self.refreshConnections()
                // Surface any newly-granted-but-unlinked account from this sync
                // without a manual "check" step.
                self.refreshAvailableAccounts(connection: connection, silent: true)
            }
        }
    }

    /// Connections currently replaying their full Plaid history. Drives the
    /// re-import button's spinner, and guards against a second pass being
    /// started while one is in flight.
    var reimportingConnectionIds: Set<UUID> = []

    /// Clears this connection's cursor and syncs, so Plaid replays everything
    /// it has rather than only what changed since the last pass.
    ///
    /// The recovery for transactions that were skipped at import — typically
    /// because their Plaid account wasn't mapped to a Cedar account yet, which
    /// is the state every freshly installed device starts in. Those sit behind
    /// the cursor, and no ordinary sync will offer them again.
    ///
    /// Additive by construction: replayed transactions arrive as `added`, and
    /// that path skips any `plaidTransactionId` already on a Plaid-sourced row,
    /// so existing rows keep their categories, tags, notes and transfer pairs.
    /// Map the accounts first — anything still unmapped is skipped again, and
    /// the cursor will have moved past it a second time.
    func reimportAllTransactions(connection: PlaidConnection) {
        guard !reimportingConnectionIds.contains(connection.id) else { return }
        errorMessage = nil
        let reset: PlaidConnection
        do {
            reset = try resetCursor.execute(.init(id: connection.id))
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        reimportingConnectionIds.insert(connection.id)
        Task { [weak self] in
            guard let self else { return }
            _ = await self.syncEngine.sync(connection: reset)
            await MainActor.run {
                try? self.suggestCategories.execute()
                self.reimportingConnectionIds.remove(connection.id)
                self.refreshConnections()
                self.refreshAvailableAccounts(connection: reset, silent: true)
            }
        }
    }

    /// Automatic full sync for app launch and app-foreground. Skips when a sync
    /// ran within `autoSyncMinInterval` (nothing new to fetch that soon) or when
    /// one is already in flight. Manual "Sync Now" paths bypass this throttle.
    func autoSyncIfDue() {
        if let mostRecent = connections.compactMap(\.lastSyncedAt).max(),
           Date().timeIntervalSince(mostRecent) < Self.autoSyncMinInterval {
            return
        }
        syncAllConnections()
    }

    /// Full sync across every connection, then backfill categorization. Fire and
    /// forget — the UI keeps rendering whatever state we have. Unthrottled: used
    /// by the manual Accounts "Sync Now" and, behind the throttle, by
    /// `autoSyncIfDue`. The in-flight guard prevents launch/foreground/manual
    /// passes from overlapping.
    func syncAllConnections() {
        guard !isSyncingAllConnections else { return }
        isSyncingAllConnections = true
        Task { [weak self] in
            guard let self else { return }
            _ = await self.syncEngine.syncAll()
            // Backfill the review backlog after syncing: categorizes any
            // uncategorized rows the inline pass didn't reach (pre-existing
            // transactions, or ones a map improvement now covers). Idempotent.
            await MainActor.run {
                try? self.suggestCategories.execute()
                self.refreshConnections()
                self.isSyncingAllConnections = false
            }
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
            await self?.reconcileBalancesNow(connection: connection)
        }
    }

    /// Awaitable form, for a caller that has to reload once the new balances
    /// are written — polling `syncStatus` can't tell, because `connections`
    /// is only refreshed when the reconcile ends.
    func reconcileBalancesNow(connection: PlaidConnection) async {
        reconcilingConnectionIds.insert(connection.id)
        await performReconciliation(connection: connection)
        reconcilingConnectionIds.remove(connection.id)
        refreshConnections()
    }

    private func performReconciliation(connection: PlaidConnection) async {
        // Reuse syncStatus so the existing row spinner / status dot reads
        // correctly during reconciliation — no parallel UI state needed. The
        // balance fetch + opening-balance math live on the sync engine.
        var working = connection
        working.syncStatus = .syncing
        working.lastErrorMessage = nil
        try? connectionsRepo.save(working)

        switch await syncEngine.reconcileBalances(connection: connection) {
        case .failed(let errorMessage):
            working.syncStatus = .error
            working.lastErrorMessage = errorMessage
            reconcileNotes[connection.id] = nil
        case .reconciled(let changes):
            working.syncStatus = .idle
            working.lastErrorMessage = nil
            let now = Date()
            working.lastSyncedAt = now
            let accounts = Dictionary(
                ((try? accountsRepo.fetchAll()) ?? []).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first })
            let adjusted = changes
                .filter { $0.value != 0 }
                .compactMap { id, change -> (accountId: UUID, name: String, change: Decimal, currency: String)? in
                    guard let account = accounts[id] else { return nil }
                    return (id, account.name, change, account.currency)
                }
                .sorted { $0.name < $1.name }
            reconcileNotes[connection.id] = ReconcileNote(
                at: now, adjusted: adjusted, accountCount: changes.count)
        }
        try? connectionsRepo.save(working)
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

    /// Re-authorize an existing connection in Plaid *update mode* so a
    /// newly-opened account (e.g. a new credit card) can be granted to Cedar
    /// WITHOUT consuming a second Plaid Item slot. Distinct from the Available
    /// list (`refreshAvailableAccounts`), which only shows accounts the Item has
    /// *already* been granted — an OAuth bank (Chase) won't expose a new account
    /// there until the user re-authorizes here.
    ///
    /// Reuses the same Hosted Link auth session as first-time setup; setting
    /// `relinkingConnectionId` routes completion to `completeRelink` (which
    /// re-lists the connection's accounts) instead of the new-Item add path.
    func startRelink(connection: PlaidConnection) {
        guard relinkingConnectionId == nil else { return }
        errorMessage = nil
        let lookup = keychain.accessTokenLookup(keychainTag: connection.keychainTag)
        guard case .found(let token) = lookup else {
            errorMessage = lookup.failureMessage
            return
        }
        relinkingConnectionId = connection.id
        requestLinkToken(relinkAccessToken: token)
    }

    /// Finalizes a relink after a Hosted Link result. No public token is
    /// exchanged and no Item is created — on completion we simply re-check the
    /// connection's accounts so a newly granted one surfaces to map. Called
    /// from the auth-session completion (a fired redirect signals "done" even
    /// before Plaid records the session) and the waiting-sheet poll fallback
    /// (where only a recorded result is actionable, so pending keeps waiting).
    private func completeRelink(connectionId: UUID, outcome: HostedLinkOutcome?, callbackFired: Bool) {
        switch outcome {
        case .failed(let message):
            if let message { errorMessage = message }
            phase = .idle
            relinkingConnectionId = nil
        case .success:
            phase = .idle
            relinkingConnectionId = nil
            recheckAfterRelink(connectionId: connectionId)
        case .pending, .none:
            if callbackFired {
                // Redirect fired but Plaid hasn't recorded the session yet —
                // treat it as done and re-check. The grant update is what
                // matters, not the (deliberately unused) public token.
                phase = .idle
                relinkingConnectionId = nil
                recheckAfterRelink(connectionId: connectionId)
            } else if case .awaitingHostedCompletion = phase {
                // Polling fallback, nothing recorded yet — keep waiting.
                return
            } else {
                // Auth session dismissed without completing — user backed out.
                phase = .idle
                relinkingConnectionId = nil
            }
        }
    }

    /// After a relink, re-list the institution's accounts so the newly granted
    /// one appears in the Available list. Not silent — the relink was an
    /// explicit user action, so surface any fetch error. Idempotent: if Plaid
    /// hasn't propagated the grant yet it finds nothing and the user can expand
    /// Manage Accounts again to re-check. The disclosure that hosts the relink
    /// button is already open, so the result renders in place.
    private func recheckAfterRelink(connectionId: UUID) {
        guard let connection = connections.first(where: { $0.id == connectionId }) else { return }
        refreshAvailableAccounts(connection: connection, silent: false)
    }

    /// Fetches the institution's accounts and populates the connection's
    /// Available list (accounts with no link yet — newly opened at the bank, or
    /// previously unlinked). Replaces the old manual "Check for new accounts"
    /// button: it runs automatically when the user expands Manage Accounts,
    /// after a per-connection sync, and after a relink. `silent` suppresses the
    /// inline error surface for the automatic/background callers so a transient
    /// blip doesn't flash an error the user never asked for.
    func refreshAvailableAccounts(connection: PlaidConnection, silent: Bool = false) {
        guard !checkingForNewAccounts.contains(connection.id) else { return }
        checkingForNewAccounts.insert(connection.id)
        if !silent { errorMessage = nil }
        Task { [weak self] in
            await self?.performRefreshAvailableAccounts(connection: connection, silent: silent)
        }
    }

    private func performRefreshAvailableAccounts(connection: PlaidConnection, silent: Bool) async {
        defer { checkingForNewAccounts.remove(connection.id) }
        let lookup = keychain.accessTokenLookup(keychainTag: connection.keychainTag)
        guard case .found(let token) = lookup else {
            if !silent { errorMessage = lookup.failureMessage }
            return
        }
        do {
            let response = try await api.getAccounts(accessToken: token)
            let linked = Set(((try? linksRepo.fetch(connectionId: connection.id)) ?? []).map(\.plaidAccountId))
            availableAccountsByConnection[connection.id] = response.accounts
                .filter { !linked.contains($0.account_id) }
        } catch let apiErr as PlaidAPIError {
            if !silent { errorMessage = apiErr.errorDescription }
        } catch {
            if !silent { errorMessage = error.localizedDescription }
        }
    }

    /// Link one previously-unmapped Plaid account by reusing the mapping sheet
    /// with a single row. `deletesConnectionOnCancel: false` keeps the existing
    /// connection intact if the user backs out. Choosing "link to existing" in
    /// the sheet re-attaches a previously-unlinked Cedar account, reconnecting
    /// its history.
    func linkAvailableAccount(connection: PlaidConnection, plaidAccount: PlaidAccount) {
        errorMessage = nil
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
                _ = try saveMapping.execute(.init(connectionId: connection.id, institutionName: name, items: items))
            }
            availableAccountsByConnection[connection.id] = unmatched

            // Pull history, then reconcile each linked account to its live
            // Plaid balance. The sync itself snapshots signed bank balances
            // onto the links (drift tracking), so reconciliation reads those
            // instead of re-fetching or re-signing here.
            _ = await syncEngine.sync(connection: connection)
            for item in items {
                guard let link = try? linksRepo.fetch(plaidAccountId: item.plaidAccountId),
                      let signedTarget = link.lastKnownBalance
                else { continue }
                syncEngine.reconcileAccountBalance(
                    accountId: link.cedarAccountId, signedTarget: signedTarget)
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

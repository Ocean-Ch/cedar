import Foundation

/// Orchestrates Plaid → Cedar transaction sync (Flow C).
///
/// For each `PlaidConnection`, paginates `/transactions/sync` until
/// `has_more == false`, applying `added` / `modified` / `removed` lists
/// per the spec: new transactions run through `CategorizationPipeline`
/// (user rules, then the Plaid PFC map), which also decides the review
/// flag — rule matches are trusted, everything else queues for review;
/// modified rows only update sync-managed fields (`amount`, `date`,
/// `merchant`, `isPending`); removed rows are deleted.
///
/// The engine is `@MainActor` because it mutates UI-visible state on
/// `PlaidConnection` (`syncStatus`, `lastErrorMessage`, `lastSyncedAt`)
/// during the sync, and the existing repositories are synchronous.
///
/// Per architecture rules, this is infrastructure rather than a use
/// case — it loops, calls multiple repos, and chains a network call. It
/// doesn't violate the "no use case calls a use case" rule because it
/// isn't a use case; it's the single integration point that ties Plaid
/// (network), repositories, and the rule engine together.
@MainActor
final class PlaidSyncEngine {

    // MARK: - Dependencies

    private let api: PlaidAPIClient
    private let keychain: PlaidKeychainService
    private let connections: PlaidConnectionRepositoryProtocol
    private let links: PlaidAccountLinkRepositoryProtocol
    private let accounts: AccountRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol
    private let rules: RuleRepositoryProtocol
    private let tags: TagRepositoryProtocol
    private let categories: CategoryRepositoryProtocol
    private let valueSnapshots: AccountValueSnapshotRepositoryProtocol
    private let holdings: InvestmentHoldingRepositoryProtocol
    private let parked: ParkedPlaidTransactionRepositoryProtocol

    init(
        api: PlaidAPIClient,
        keychain: PlaidKeychainService,
        connections: PlaidConnectionRepositoryProtocol,
        links: PlaidAccountLinkRepositoryProtocol,
        accounts: AccountRepositoryProtocol,
        transactions: TransactionRepositoryProtocol,
        rules: RuleRepositoryProtocol,
        tags: TagRepositoryProtocol,
        categories: CategoryRepositoryProtocol,
        valueSnapshots: AccountValueSnapshotRepositoryProtocol,
        holdings: InvestmentHoldingRepositoryProtocol,
        parked: ParkedPlaidTransactionRepositoryProtocol
    ) {
        self.parked = parked
        self.valueSnapshots = valueSnapshots
        self.holdings = holdings
        self.api = api
        self.keychain = keychain
        self.connections = connections
        self.links = links
        self.accounts = accounts
        self.transactions = transactions
        self.rules = rules
        self.tags = tags
        self.categories = categories
    }

    // MARK: - Result types

    struct SyncReport: Equatable {
        var connectionId: UUID
        var added: Int = 0
        var modified: Int = 0
        var removed: Int = 0
        var skipped: Int = 0
        var error: String?
    }

    // MARK: - Public API

    /// Runs sync for every configured connection. Used on app launch and
    /// from the Settings "Sync All" affordance.
    @discardableResult
    func syncAll() async -> [SyncReport] {
        let all = (try? connections.fetchAll()) ?? []
        var reports: [SyncReport] = []
        for connection in all {
            reports.append(await sync(connection: connection))
        }
        return reports
    }

    /// Runs sync for a single connection. Used by the Settings per-row
    /// "Sync Now" button.
    @discardableResult
    func sync(connection: PlaidConnection) async -> SyncReport {
        var report = SyncReport(connectionId: connection.id)
        var working = connection
        working.syncStatus = .syncing
        working.lastErrorMessage = nil
        try? connections.save(working)

        let lookup = keychain.accessTokenLookup(keychainTag: working.keychainTag)
        guard case .found(let accessToken) = lookup else {
            return finish(working, with: report, error: lookup.failureMessage ?? "Keychain error")
        }

        // Cache the rule list once per sync — rules rarely change mid-sync
        // and re-fetching for every page would be wasteful.
        let activeRules = (try? rules.fetchActive()) ?? []

        var cursor = working.cursor
        do {
            // Ask Plaid which products this Item has before calling any
            // product endpoint. Calling one the Item lacks doesn't fail — it
            // quietly adds that product and its monthly subscription (e.g.
            // `/transactions/sync` on a brokerage linked for investments).
            // `/accounts/get` is free and returns the balances recorded below.
            let accountsResponse = try await api.getAccounts(accessToken: accessToken)
            let products = Self.products(of: accountsResponse.item)

            if products.contains(.transactions) {
                // Transactions that arrived before their account was mapped —
                // on this device or, with iCloud sync, on another — go in
                // first, now that a mapping may exist.
                try replayParked(rules: activeRules)
                var pageCount = 0
                while true {
                    pageCount += 1
                    let page = try await api.syncTransactions(
                        accessToken: accessToken,
                        cursor: cursor
                    )
    
                    let pageReport = try applyPage(page, rules: activeRules)
                    report.added += pageReport.added
                    report.modified += pageReport.modified
                    report.removed += pageReport.removed
                    report.skipped += pageReport.skipped
    
                    cursor = page.next_cursor
                    working.cursor = cursor
                    try? connections.save(working)
    
                    if !page.has_more { break }
                    // Defensive cap — Plaid pages should terminate, but guard
                    // against an unexpected infinite loop.
                    if pageCount > 50 { break }
                }
                // Now that this connection's pages are in the ledger, first undo any
                // stale transfer classifications (orphaned legs, or pairs the gate no
                // longer allows), then link the two legs of any internal transfer
                // (e.g. a credit-card payment) so they drop out of spending reports.
                reconcileTransferPairs()
                pairTransfers()
            }

            if products.contains(.investments) {
                // Positions and today's market value for each linked
                // brokerage account. Covered by the Item's Investments
                // Holdings subscription, so every sync is free.
                let holdingsResponse = try await api.getInvestmentHoldings(accessToken: accessToken)
                applyHoldings(holdingsResponse, connectionId: working.id)
            }

            // Accounts no product on this Item keeps current follow the
            // balance Plaid reports instead of freezing at their opening
            // balance: a brokerage link's cash or card (no ledger), and a
            // brokerage shared through a bank link (no holdings — Chase's
            // Self-Directed added to a Transactions Item).
            recordReportedValues(accountsResponse.accounts, connectionId: working.id, products: products)

            // Outflows a "Transfer to account" rule sends into a brokerage.
            // After pairing, so a real two-sided pair always wins; on every
            // sync of either kind, so a newly linked brokerage picks up the
            // bank's existing outflows on its first sync.
            applyTransferRules(activeRules)

            // Stamp each link with the bank's reported balance so drift
            // (transactions Plaid never delivered) is detectable.
            stampBalances(accountsResponse.accounts, connectionId: working.id)
            working.lastSyncedAt = Date()
            working.syncStatus = .idle
            working.lastErrorMessage = nil
            try? connections.save(working)
            return report
        } catch let apiErr as PlaidAPIError {
            return finish(working, with: report, error: apiErr.errorDescription ?? "Plaid error")
        } catch {
            return finish(working, with: report, error: error.localizedDescription)
        }
    }

    // MARK: - Page application

    struct PageReport {
        var added = 0
        var modified = 0
        var removed = 0
        var skipped = 0
    }

    /// Applies one `/transactions/sync` page. Internal (not private) so the
    /// dedup / reconciliation paths can be unit-tested against an in-memory DB.
    func applyPage(
        _ page: SyncTransactionsResponse,
        rules activeRules: [Rule]
    ) throws -> PageReport {
        var report = PageReport()

        // Live categories and account types, fetched once per page. Both
        // pipeline layers guard against the category set, so a category the
        // user has deleted degrades to "no suggestion" rather than a dangling
        // categoryId; account types feed the L2 sign guard. See
        // CategorizationPipeline.
        let categoriesById = Dictionary(uniqueKeysWithValues:
            (((try? categories.fetchAll()) ?? [])).map { ($0.id, $0) })
        let accountTypesById = Dictionary(uniqueKeysWithValues:
            (((try? accounts.fetchAll()) ?? [])).map { ($0.id, $0.type) })

        // ---- added ----
        for plaidTxn in page.added {
            guard let link = try links.fetch(plaidAccountId: plaidTxn.account_id) else {
                try park(plaidTxn)
                report.skipped += 1
                continue
            }
            // Dedup against the unique index on plaidTransactionId. The
            // index also enforces this server-side, but a cheap pre-check
            // avoids needlessly running the rule engine.
            if let existing = try transactions.fetch(plaidTransactionId: plaidTxn.transaction_id),
               existing.importSource == "plaid"
            {
                report.skipped += 1
                continue
            }

            // Pending → posted: Plaid re-issues the transaction under a NEW id
            // and points back at the superseded pending row via
            // `pending_transaction_id`. Reconcile that row in place — moving it
            // onto the posted id and refreshing sync-managed fields, while
            // keeping the user's category / tags / note — instead of inserting a
            // second copy. Without this, every posting doubled the transaction.
            if let pendingId = plaidTxn.pending_transaction_id,
               var superseded = try transactions.fetch(plaidTransactionId: pendingId),
               superseded.importSource == "plaid"
            {
                superseded.plaidTransactionId = plaidTxn.transaction_id
                applySyncedFields(from: plaidTxn, onto: &superseded)
                try transactions.save(superseded)
                report.modified += 1
                continue
            }

            let txn = makeTransaction(
                from: plaidTxn,
                cedarAccountId: link.cedarAccountId
            )
            // Deleted by the user, here or on another device: stays deleted.
            if try transactions.wasDeleted(id: txn.id) {
                report.skipped += 1
                continue
            }
            let (toSave, tagIds) = CategorizationPipeline.run(
                txn, rules: activeRules,
                categoriesById: categoriesById, accountTypesById: accountTypesById)
            try transactions.save(toSave)
            if !tagIds.isEmpty {
                try tags.setTags(tagIds, for: toSave.id)
            }
            report.added += 1
        }

        // ---- modified ----
        for plaidTxn in page.modified {
            guard let link = try links.fetch(plaidAccountId: plaidTxn.account_id) else {
                try park(plaidTxn)
                report.skipped += 1
                continue
            }
            if var existing = try transactions.fetch(plaidTransactionId: plaidTxn.transaction_id) {
                applySyncedFields(from: plaidTxn, onto: &existing)
                try transactions.save(existing)
                report.modified += 1
            } else {
                // Treat as new — matches spec's "if not found: treat as new".
                let txn = makeTransaction(
                    from: plaidTxn,
                    cedarAccountId: link.cedarAccountId
                )
                if try transactions.wasDeleted(id: txn.id) {
                    report.skipped += 1
                    continue
                }
                let (toSave, tagIds) = CategorizationPipeline.run(
                    txn, rules: activeRules,
                    categoriesById: categoriesById, accountTypesById: accountTypesById)
                try transactions.save(toSave)
                if !tagIds.isEmpty {
                    try tags.setTags(tagIds, for: toSave.id)
                }
                report.added += 1
            }
        }

        // ---- removed ----
        // A removed transaction was reversed or never posted, so it must stop
        // counting toward balances — delete it outright rather than leaving a
        // noted row that still moves net worth. A pending leg already
        // reconciled into its posted row (in `added`) won't be found here,
        // since that row now carries the posted id, so this never
        // double-handles a pending → posted transition.
        for plaidRemoved in page.removed {
            try parked.delete(plaidTransactionId: plaidRemoved.transaction_id)
            if let existing = try transactions.fetch(plaidTransactionId: plaidRemoved.transaction_id) {
                // If this row was one leg of a transfer, un-pair its partner(s)
                // first — otherwise the survivor lingers flagged as a transfer
                // with nothing to net against, quietly excluded from spending.
                if let pairId = existing.transferPairId {
                    for var leg in try transactions.fetchTransfer(pairId: pairId) where leg.id != existing.id {
                        // A contribution leg only completed this outflow's
                        // transfer into a brokerage — it goes with it.
                        if BrokerageContribution.isLeg(leg) {
                            try transactions.delete(id: leg.id)
                            continue
                        }
                        leg.transferPairId = nil
                        leg.transferSource = nil
                        try transactions.save(leg)
                    }
                }
                try transactions.delete(id: existing.id)
                // The bank's doing, not the user's: no tombstone. The posted
                // row that replaces a removed pending one reuses its id.
                try transactions.forgetDeletion(id: existing.id)
                report.removed += 1
            }
        }

        return report
    }

    // MARK: - Parked transactions

    /// Keeps a transaction for an unmapped account. Plaid's cursor moves past
    /// it either way; parked, it is imported once the account is mapped.
    private func park(_ plaidTxn: PlaidTransaction) throws {
        guard let payload = try? JSONEncoder().encode(plaidTxn) else { return }
        try parked.save(ParkedPlaidTransaction(
            plaidTransactionId: plaidTxn.transaction_id,
            plaidAccountId: plaidTxn.account_id,
            payload: payload,
            parkedAt: Date()))
    }

    /// Imports parked transactions whose account now has a mapping.
    func replayParked(rules activeRules: [Rule]) throws {
        let ready = try parked.fetchAll().filter {
            (try? links.fetch(plaidAccountId: $0.plaidAccountId)) != nil
        }
        guard !ready.isEmpty else { return }
        let decoded = ready.compactMap { try? JSONDecoder().decode(PlaidTransaction.self, from: $0.payload) }
        for entry in ready {
            try parked.delete(plaidTransactionId: entry.plaidTransactionId)
        }
        let page = SyncTransactionsResponse(
            added: decoded, modified: [], removed: [], next_cursor: "", has_more: false)
        _ = try applyPage(page, rules: activeRules)
    }

    // MARK: - Balances

    /// Fetches `/accounts/get` for the connection and stamps every mapped
    /// link with the bank-reported current balance, signed into Cedar's
    /// ledger convention (Plaid reports a debt's balance as a positive
    /// "amount owed"; Cedar carries debts negative). Returns the signed
    /// balance per Cedar account id so callers can reconcile against it.
    @discardableResult
    func snapshotBalances(connection: PlaidConnection) async throws -> [UUID: Decimal] {
        guard let accessToken = keychain.getAccessToken(keychainTag: connection.keychainTag) else {
            return [:]
        }
        let response = try await api.getAccounts(accessToken: accessToken)
        return stampBalances(response.accounts, connectionId: connection.id)
    }

    /// Stamps each mapped link with its Plaid-reported balance (see
    /// `snapshotBalances`) and returns the signed balance per Cedar account.
    @discardableResult
    func stampBalances(_ plaidAccounts: [PlaidAccount], connectionId: UUID) -> [UUID: Decimal] {
        let connectionLinks = (try? links.fetch(connectionId: connectionId)) ?? []
        let now = Date()
        var signedByCedarId: [UUID: Decimal] = [:]
        for plaidAccount in plaidAccounts {
            guard var link = connectionLinks.first(where: { $0.plaidAccountId == plaidAccount.account_id }),
                  let rawBalance = plaidAccount.balances.current,
                  let account = try? accounts.fetch(id: link.cedarAccountId)
            else { continue }
            let magnitude = Self.decimal(from: rawBalance)
            let signed = account.type == .credit ? -magnitude : magnitude
            link.lastKnownBalance = signed
            link.lastBalanceSyncAt = now
            try? links.save(link)
            signedByCedarId[link.cedarAccountId] = signed
        }
        return signedByCedarId
    }

    /// Fetches the connection's current Plaid balances and rewrites each
    /// linked account's `openingBalance` so its live balance equals what the
    /// bank reports right now. Useful for (a) accounts created before the
    /// signed-seed fix landed and (b) drift correction when Plaid
    /// retroactively adjusts older transactions. Returns an error message on
    /// failure (for the connection row), nil on success.
    ///
    /// Note: this rewrites openingBalance for "link to existing" mappings
    /// too — the caller owns that consent (the Settings Reconcile button is
    /// an explicit user action).
    func reconcileBalances(connection: PlaidConnection) async -> ReconcileOutcome {
        let lookup = keychain.accessTokenLookup(keychainTag: connection.keychainTag)
        guard case .found = lookup else {
            return .failed(lookup.failureMessage ?? "Keychain error")
        }
        do {
            let signedTargets = try await snapshotBalances(connection: connection)
            guard !signedTargets.isEmpty else {
                return .failed("Plaid returned no balances for this connection's accounts")
            }
            // A market-valued account's balance is the brokerage's own figure
            // (its latest value snapshot); an opening balance never reaches
            // it, so there is nothing to reconcile.
            let marketValued = Set(((try? valueSnapshots.fetchAll()) ?? []).map(\.accountId))
            var changes: [UUID: Decimal] = [:]
            for (accountId, target) in signedTargets where !marketValued.contains(accountId) {
                if let change = reconcileAccountBalance(accountId: accountId, signedTarget: target) {
                    changes[accountId] = change
                }
            }
            return .reconciled(changes)
        } catch let apiErr as PlaidAPIError {
            return .failed(apiErr.errorDescription ?? "Plaid error")
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// What a Reconcile did, so the UI can say so instead of finishing
    /// silently.
    enum ReconcileOutcome: Equatable {
        case failed(String)
        /// How much each ledger account's balance moved to meet the bank's —
        /// zero for an account that already matched.
        case reconciled([UUID: Decimal])
    }

    /// Adjusts one account's `openingBalance` so that
    /// `openingBalance + sum(posted transactions) == signedTarget` — i.e. the
    /// account's live balance lands exactly on what the bank reports.
    ///
    /// `signedTarget` is the *signed* live balance in Cedar's ledger —
    /// negative for debts. Callers own the sign: the mapping seed is already
    /// signed, and `snapshotBalances` signs the raw Plaid balance. Re-signing
    /// here would double-flip debts back to positive.
    ///
    /// Every posted row counts, hand-entered ones included. The bank's
    /// balance already contains everything that really happened on the
    /// account, so a manual row — history typed in from before Plaid's
    /// window, say — is part of what the opening balance must make room for.
    /// Summing only Plaid rows left those entries on top of the bank's
    /// figure: live ≠ bank by exactly their total, and Reconcile could never
    /// close the drift it exists to close. Pending rows are excluded (see
    /// `Sequence.posted`): `signedTarget` is the bank's posted balance, so
    /// the sum must be posted-only or the opening balance would absorb the
    /// pending amount and read high once the charge posts.
    ///
    /// Returns how far the live balance moved (the new opening balance minus
    /// the old), or nil when the account is gone or the write failed.
    @discardableResult
    func reconcileAccountBalance(accountId: UUID, signedTarget: Decimal) -> Decimal? {
        do {
            guard var account = try accounts.fetch(id: accountId) else { return nil }
            let all = try transactions.fetchAll(
                filter: TransactionFilter(accountId: accountId)
            )
            let postedSum = all
                .posted
                .reduce(Decimal.zero) { $0 + $1.amount }
            let previous = account.openingBalance
            account.openingBalance = signedTarget - postedSum
            try accounts.save(account)
            return account.openingBalance - previous
        } catch {
            // Best-effort: the account keeps its old opening balance and the
            // mismatch notice on its page stays up.
            #if DEBUG
            print("[PlaidSync] reconcile failed for \(accountId): \(error)")
            #endif
            return nil
        }
    }

    // MARK: - Transfer pairing

    /// Plaid `personal_finance_category.primary` values that denote money
    /// moving between accounts rather than real spending/income.
    private static let transferPrimaries = ["TRANSFER_IN", "TRANSFER_OUT", "LOAN_PAYMENTS"]

    /// How far apart (days) the two legs of a transfer may post and still pair.
    /// Credit-card payments usually clear same-day or within a day or two.
    private static let transferMatchWindowDays = 5

    /// Whether Plaid's `personal_finance_category.detailed` denotes money
    /// moving between accounts rather than real spending/income. Internal so
    /// the unit tests can exercise the gate.
    static func isTransferCategory(_ detailed: String?) -> Bool {
        guard let detailed else { return false }
        return transferPrimaries.contains { detailed == $0 || detailed.hasPrefix($0 + "_") }
    }

    /// Whether a transfer-class row is safe to pair *automatically*. The plain
    /// `isTransferCategory` gate is deliberately broad, but two families of it
    /// almost always move money to/from an *external* party rather than between
    /// the user's own accounts:
    ///
    /// - `*_FROM_APPS` — Zelle / Venmo / PayPal / Cash App P2P sends.
    /// - `*_WIRE` — outgoing/incoming wires (e.g. Wise).
    ///
    /// Auto-pairing these only ever produces false positives: a $2,000 Zelle to
    /// a friend coincidentally equals a $2,000 credit elsewhere and gets hidden
    /// from spending. They stay eligible for *manual* `MarkTransferUseCase`
    /// pairing — the user knows when a wire really moved to their own account.
    static func isAutoPairable(_ detailed: String?) -> Bool {
        guard let detailed, isTransferCategory(detailed) else { return false }
        return !(detailed.hasSuffix("_FROM_APPS") || detailed.hasSuffix("_WIRE"))
    }

    /// Links the two legs of internal transfers — e.g. a credit-card payment
    /// is an outflow on checking plus the matching credit on the card — by
    /// stamping both with a shared `transferPairId`. Spending reports already
    /// exclude `transferPairId != nil`, so pairing is all that's needed to
    /// stop a transfer being double-counted as spending.
    ///
    /// Conservative, two-sided matching (see `matchTransferPairs`). Unmatched
    /// transfer-class rows are left as normal transactions (a payment to an
    /// untracked card still counts as spending — its purchases were never
    /// recorded either). Idempotent: only unpaired rows are considered, so
    /// re-running across syncs never disturbs existing pairs or manual
    /// transfers.
    private func pairTransfers() {
        pairReversals(in: (try? transactions.fetchAll(filter: TransactionFilter())) ?? [])
        let candidates = ((try? transactions.fetchAll(filter: TransactionFilter())) ?? [])
            .filter {
                $0.importSource == "plaid"
                    && $0.transferPairId == nil
                    && Self.isAutoPairable($0.plaidCategory)
            }
        guard !candidates.isEmpty else { return }

        for (out, inflow) in Self.matchTransferPairs(
            candidates,
            windowDays: Self.transferMatchWindowDays,
            currencyByAccount: currencyByAccount()
        ) {
            // Derived from the legs, so two devices pairing the same transfer
            // on their own produce the same pair.
            let pairId = StableID.transferPair(out.id, inflow.id)
            var outLeg = out
            var inLeg = inflow
            outLeg.transferPairId = pairId
            inLeg.transferPairId = pairId
            outLeg.transferSource = .auto
            inLeg.transferSource = .auto
            // A transfer is not spending: drop any auto-suggested category so
            // the leg can't pollute reports, and take it out of the review
            // queue — pairing *is* its classification. A manually categorized
            // leg keeps its category (deliberate user intent).
            clearAutoCategoryForTransfer(&outLeg)
            clearAutoCategoryForTransfer(&inLeg)
            try? transactions.save(outLeg)
            try? transactions.save(inLeg)
        }
    }

    /// Pairs a bank's reversal with the entry it undoes — a card payment that
    /// bounced (+$1,700 "MOBILE PAYMENT", then −$1,700 "RETURNED CHECK") —
    /// so neither counts as spending or income. Same shape a manual
    /// `MarkTransferUseCase` reversal produces, stamped `.auto`.
    private func pairReversals(in all: [Transaction]) {
        for (reversal, original) in Self.matchReversals(all, windowDays: Self.transferMatchWindowDays) {
            let pairId = StableID.transferPair(reversal.id, original.id)
            var a = reversal
            var b = original
            a.transferPairId = pairId
            b.transferPairId = pairId
            a.transferSource = .auto
            b.transferSource = .auto
            clearAutoCategoryForTransfer(&a)
            clearAutoCategoryForTransfer(&b)
            try? transactions.saveAll([a, b])
        }
    }

    /// Whether a row is the bank undoing an earlier entry. Plaid files a
    /// returned payment under `BANK_FEES_INSUFFICIENT_FUNDS`; issuers also
    /// spell it out in the description ("RETURNED CHECK", "PAYMENT
    /// REVERSAL").
    static func isReversalEntry(_ txn: Transaction) -> Bool {
        if txn.plaidCategory?.hasPrefix("BANK_FEES_INSUFFICIENT_FUNDS") == true { return true }
        let merchant = txn.merchant.uppercased()
        return merchant.contains("RETURNED") || merchant.contains("REVERSAL")
    }

    /// Pure matcher for `pairReversals`: each unpaired, posted Plaid row that
    /// reads as a reversal (`isReversalEntry`) is matched with the nearest-
    /// dated unpaired, posted row in the *same account* carrying the exact
    /// opposite amount, within `windowDays`. Requiring the reversal marker
    /// keeps two coincidentally equal-and-opposite rows (a purchase and an
    /// unrelated refund) apart. Returns `(reversal, original)`. Exposed for
    /// tests.
    static func matchReversals(_ all: [Transaction], windowDays: Int) -> [(Transaction, Transaction)] {
        let open = all.filter {
            $0.importSource == "plaid" && $0.transferPairId == nil && !$0.isPending && $0.amount != 0
        }
        let window = TimeInterval(windowDays) * 86_400
        var used = Set<UUID>()
        var pairs: [(Transaction, Transaction)] = []
        for reversal in open.filter(isReversalEntry).sorted(by: { $0.date < $1.date }) {
            guard !used.contains(reversal.id) else { continue }
            let match = open
                .filter {
                    $0.id != reversal.id
                        && !used.contains($0.id)
                        && MarkTransferUseCase.isReversal($0, reversal)
                        && abs($0.date.timeIntervalSince(reversal.date)) <= window
                }
                .min { abs($0.date.timeIntervalSince(reversal.date)) < abs($1.date.timeIntervalSince(reversal.date)) }
            guard let original = match else { continue }
            used.insert(reversal.id)
            used.insert(original.id)
            pairs.append((reversal, original))
        }
        return pairs
    }

    /// Records every unpaired outflow an active "Transfer to account" rule
    /// matches as a transfer into that rule's brokerage (see
    /// `BrokerageContribution`). Covers the whole ledger, not just this page,
    /// so a rule created before its brokerage was linked catches up on the
    /// next sync. Idempotent — linked outflows are paired and skipped.
    private func applyTransferRules(_ activeRules: [Rule]) {
        let links = BrokerageContribution.ruleLinks(
            transactions: (try? transactions.fetchAll(filter: TransactionFilter())) ?? [],
            rules: activeRules,
            accounts: (try? accounts.fetchAll()) ?? [],
            valueSnapshots: (try? valueSnapshots.fetchAll()) ?? [])
        guard !links.isEmpty else { return }
        try? transactions.saveAll(links.flatMap { [$0.outflow, $0.leg] })
    }

    /// See `pairTransfers` — auto-set categories come off a leg when it pairs;
    /// paired legs never need review.
    private func clearAutoCategoryForTransfer(_ leg: inout Transaction) {
        if leg.categoryId != nil, leg.categorySource != .manual {
            leg.categoryId = nil
            leg.categorySource = nil
        }
        leg.needsReview = false
    }

    /// Re-examines transfers that already carry a `transferPairId`, undoing two
    /// kinds of stale classification before `pairTransfers` runs:
    ///
    /// 1. **Orphans** — a pair left with a single surviving leg (its partner was
    ///    removed by the bank, or deleted out-of-band). A lone "transfer" is
    ///    excluded from spending with nothing to net against, so it silently
    ///    hides real money movement. Always un-paired, whatever its source.
    /// 2. **Rules that have since tightened** — an *auto-paired* pair (every
    ///    leg carries `transferSource == .auto`) whose categories no longer
    ///    pass `isAutoPairable` — e.g. a Zelle send or wire the old, broader
    ///    gate matched — or whose legs sit in accounts of different currencies
    ///    (a real transfer never moves the same number across two currencies;
    ///    such a pair predates the matcher's same-currency guard). Un-paired so
    ///    it counts as spending again; `pairTransfers` won't re-pair it because
    ///    the gate now excludes it.
    ///
    /// Provenance decides rule 2: only pairs the matcher itself made are
    /// re-examined. A `manual` pair — whatever its shape, including two
    /// equal-magnitude Plaid legs — is direct user intent and is only ever
    /// undone by an explicit unmark. (Migration 008 backfills pre-provenance
    /// pairs as manual for the same reason.) Idempotent — a healthy pair is
    /// inspected and left as-is. Internal (not private) so the reconciliation
    /// path can be unit-tested.
    func reconcileTransferPairs() {
        let paired = ((try? transactions.fetchAll(filter: TransactionFilter())) ?? [])
            .filter { $0.transferPairId != nil }
        let byPair = Dictionary(grouping: paired, by: { $0.transferPairId! })
        let currencies = currencyByAccount()

        for (_, legs) in byPair {
            // A transfer into a brokerage: its contribution leg exists only to
            // complete the outflow. Alone it is deleted, not left behind as a
            // deposit; paired, it follows the outflow's amount and date (the
            // bank can restate both when a pending row posts).
            if let leg = legs.first(where: BrokerageContribution.isLeg) {
                if let outflow = legs.first(where: { !BrokerageContribution.isLeg($0) }) {
                    if let updated = BrokerageContribution.refreshed(leg, following: outflow) {
                        try? transactions.save(updated)
                    }
                } else {
                    try? transactions.delete(id: leg.id)
                }
                continue
            }
            let unlink: Bool
            if legs.count < 2 {
                unlink = true  // orphaned — broken regardless of how it was made
            } else if legs.count == 2, MarkTransferUseCase.isReversal(legs[0], legs[1]) {
                unlink = false  // a reversal: one account, equal and opposite
            } else if legs.allSatisfy({ $0.transferSource == .auto }),
                      legs.count == 2,
                      legs.allSatisfy({ $0.importSource == "plaid" }),
                      abs(legs[0].amount) == abs(legs[1].amount) {
                let crossCurrency = Set(legs.compactMap { currencies[$0.accountId] }).count > 1
                unlink = crossCurrency || !legs.allSatisfy { Self.isAutoPairable($0.plaidCategory) }
            } else {
                unlink = false  // manual (or legacy-unknown) — leave alone
            }
            guard unlink else { continue }
            for leg in legs {
                var cleared = leg
                cleared.transferPairId = nil
                cleared.transferSource = nil
                // The leg counts as spending again; if it has no category it
                // re-enters the review backlog so the next backfill pass (or
                // the user) can place it.
                if cleared.categoryId == nil {
                    cleared.needsReview = true
                }
                try? transactions.save(cleared)
            }
        }
    }

    /// Pure two-sided matcher: given a set of transfer-class candidates,
    /// returns `(outflow, inflow)` pairs that should share a `transferPairId`.
    /// A pair requires equal magnitude, opposite sign, different Cedar
    /// accounts, the *same account currency* (500 CAD out is never 500 USD in),
    /// and posting dates within `windowDays`.
    ///
    /// Among eligible counter-legs, an outflow prefers one sharing a bank
    /// reference token (see `referenceTokens`) — TD stamps the same code (e.g.
    /// "LU100") on both legs, which disambiguates same-day equal-amount
    /// clusters that dates alone cannot — then falls back to the
    /// *nearest-dated* still-unused inflow. No IO — exposed for tests.
    ///
    /// `currencyByAccount` maps each account to its currency; an account
    /// missing from the map is treated as compatible (production always passes
    /// a complete map, so this only relaxes synthetic test fixtures).
    static func matchTransferPairs(
        _ candidates: [Transaction],
        windowDays: Int,
        currencyByAccount: [UUID: String] = [:]
    ) -> [(Transaction, Transaction)] {
        // Bucket by absolute amount so matching is near-linear: only legs of
        // equal magnitude can pair. Plaid amounts are 2dp and opposite legs
        // share an exact magnitude, so Decimal keys compare cleanly.
        var byMagnitude: [Decimal: [Transaction]] = [:]
        for txn in candidates {
            byMagnitude[abs(txn.amount), default: []].append(txn)
        }

        func sameCurrency(_ a: UUID, _ b: UUID) -> Bool {
            guard let ca = currencyByAccount[a], let cb = currencyByAccount[b] else { return true }
            return ca == cb
        }

        let window = TimeInterval(windowDays * 24 * 60 * 60)
        var pairs: [(Transaction, Transaction)] = []
        for (_, group) in byMagnitude {
            let outflows = group.filter { $0.amount < 0 }.sorted { $0.date < $1.date }
            let inflows = group.filter { $0.amount > 0 }.sorted { $0.date < $1.date }
            var usedInflows = Set<UUID>()
            for out in outflows {
                let outTokens = referenceTokens(in: out.merchant)
                let eligible = inflows.filter { inflow in
                    !usedInflows.contains(inflow.id)
                        && inflow.accountId != out.accountId
                        && sameCurrency(inflow.accountId, out.accountId)
                        && abs(inflow.date.timeIntervalSince(out.date)) <= window
                }
                let match = eligible.min { lhs, rhs in
                    let lhsRank = (outTokens.isDisjoint(with: referenceTokens(in: lhs.merchant)) ? 1 : 0,
                                   abs(lhs.date.timeIntervalSince(out.date)))
                    let rhsRank = (outTokens.isDisjoint(with: referenceTokens(in: rhs.merchant)) ? 1 : 0,
                                   abs(rhs.date.timeIntervalSince(out.date)))
                    return lhsRank < rhsRank
                }
                guard let match else { continue }
                usedInflows.insert(match.id)
                pairs.append((out, match))
            }
        }
        return pairs
    }

    /// Bank reference tokens in a merchant string — the codes institutions
    /// stamp on *both* legs of an internal transfer (TD: "LU100 TFR-TO …" /
    /// "LU100 TFR-FR …"; Chase: a shared "transaction#: 297…"). A token is any
    /// alphanumeric run containing a digit: mixed runs of 4+ characters, or
    /// digit-only runs of 5+ (so years and last-4 account fragments don't
    /// create false affinity). Exposed for tests.
    static func referenceTokens(in merchant: String) -> Set<String> {
        let runs = merchant.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return Set(runs.compactMap { run in
            let hasDigit = run.contains(where: \.isNumber)
            let hasLetter = run.contains(where: \.isLetter)
            guard hasDigit else { return nil }
            let minLength = hasLetter ? 4 : 5
            return run.count >= minLength ? String(run) : nil
        })
    }

    /// Account-id → currency for the matcher's same-currency guard and the
    /// reconcile pass's cross-currency check.
    private func currencyByAccount() -> [UUID: String] {
        Dictionary(uniqueKeysWithValues:
            ((try? accounts.fetchAll()) ?? []).map { ($0.id, $0.currency) })
    }

    // MARK: - Mapping helpers

    /// Copies Plaid's sync-managed fields (`amount`, `date`, `merchant`,
    /// `isPending`, `plaidCategory`) onto an existing row, leaving user-owned
    /// fields — category, tags, note, `needsReview` — untouched. Shared by the
    /// `modified` path and the pending → posted reconciliation in `added`.
    private func applySyncedFields(from plaidTxn: PlaidTransaction, onto existing: inout Transaction) {
        existing.amount = signedAmount(from: plaidTxn.amount)
        existing.date = Self.parseDate(plaidTxn.authorized_date ?? plaidTxn.date) ?? existing.date
        existing.merchant = plaidTxn.merchant_name?.nilIfBlank ?? plaidTxn.name
        existing.isPending = plaidTxn.pending
        if let category = plaidTxn.personal_finance_category?.detailed {
            existing.plaidCategory = category
        }
    }

    /// Translates a `PlaidTransaction` into a Cedar `Transaction`.
    private func makeTransaction(
        from plaidTxn: PlaidTransaction,
        cedarAccountId: UUID
    ) -> Transaction {
        let date = Self.parseDate(plaidTxn.authorized_date ?? plaidTxn.date) ?? Date()
        let merchant = plaidTxn.merchant_name?.nilIfBlank ?? plaidTxn.name
        return Transaction(
            // The same on every device that imports it (see StableID).
            id: StableID.plaidTransaction(
                transactionId: plaidTxn.transaction_id,
                pendingTransactionId: plaidTxn.pending_transaction_id),
            createdAt: Date(),
            accountId: cedarAccountId,
            amount: signedAmount(from: plaidTxn.amount),
            date: date,
            merchant: merchant,
            note: nil,
            categoryId: nil,
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil,
            transferPairId: nil,
            isPending: plaidTxn.pending,
            plaidTransactionId: plaidTxn.transaction_id,
            importSource: "plaid",
            needsReview: true,
            plaidCategory: plaidTxn.personal_finance_category?.detailed
        )
    }

    /// Plaid reports positive = money out of the account, negative = money in.
    /// Cedar's ledger is sign-based and type-agnostic (see `AccountsViewModel`):
    /// a positive live balance is an asset, a negative one is a debt. Negating
    /// Plaid's amount satisfies this for *every* account type — a chequing
    /// debit lowers the balance, a credit-card charge drives it more negative
    /// (more owed), and a card payment (Plaid negative) raises it toward zero.
    /// There is deliberately no per-type special case.
    private func signedAmount(from plaidAmount: Double) -> Decimal {
        -Self.decimal(from: plaidAmount)
    }

    private static func decimal(from double: Double) -> Decimal {
        // Round-trip via a fixed-decimal string to avoid binary-FP noise
        // (e.g. 12.34 → 12.339999…). Plaid amounts have 2 dp.
        let s = String(format: "%.2f", double)
        return Decimal(string: s) ?? Decimal(double)
    }

    /// Plaid dates are calendar days (YYYY-MM-DD). Anchor them to *local*
    /// midnight: the UI formats dates in the local zone, so UTC-midnight
    /// anchoring rendered every imported row one day early west of
    /// Greenwich. Migration 010 re-anchored the rows stored before this fix.
    private static func parseDate(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: string)
    }

    // MARK: - Investments

    /// The products an Item has, as far as Cedar's two flows care. An Item
    /// that reports no product lists at all is treated as `transactions` —
    /// the only kind Cedar created before brokerages were supported.
    static func products(of item: PlaidItem) -> Set<PlaidProduct> {
        if item.products == nil && item.billed_products == nil {
            return [.transactions]
        }
        return Set(PlaidProduct.allCases.filter { item.has($0) })
    }

    /// Applies one `/investments/holdings/get` response: for every investment
    /// account on the connection that is mapped to a Cedar account, replaces
    /// its positions and records today's market value as that account's
    /// `AccountValueSnapshot` — which from then on is its live balance.
    ///
    /// The value is the brokerage's own account balance (positions plus
    /// uninvested cash), falling back to the sum of position values when the
    /// brokerage reports no balance. Internal so tests can drive it with a
    /// hand-built response.
    func applyHoldings(
        _ response: InvestmentHoldingsResponse,
        connectionId: UUID,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let connectionLinks = (try? links.fetch(connectionId: connectionId)) ?? []
        let securitiesById = Dictionary(
            response.securities.map { ($0.security_id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let holdingsByAccount = Dictionary(grouping: response.holdings, by: \.account_id)
        let today = calendar.startOfDay(for: now)

        for plaidAccount in response.accounts where plaidAccount.type == "investment" {
            guard let link = connectionLinks.first(where: { $0.plaidAccountId == plaidAccount.account_id }),
                  let account = try? accounts.fetch(id: link.cedarAccountId)
            else { continue }

            let positions: [InvestmentHolding] = (holdingsByAccount[plaidAccount.account_id] ?? []).map { holding in
                let security = securitiesById[holding.security_id]
                return InvestmentHolding(
                    id: UUID(),
                    accountId: account.id,
                    securityId: holding.security_id,
                    ticker: security?.ticker_symbol,
                    name: security?.name ?? security?.ticker_symbol ?? "Unknown security",
                    securityType: security?.type,
                    quantity: Self.preciseDecimal(from: holding.quantity),
                    price: Self.preciseDecimal(from: holding.institution_price),
                    value: Self.decimal(from: holding.institution_value),
                    costBasis: holding.cost_basis.map { Self.decimal(from: $0) },
                    currency: holding.iso_currency_code
                        ?? security?.iso_currency_code
                        ?? plaidAccount.balances.iso_currency_code
                        ?? account.currency,
                    asOf: Self.parseDate(holding.institution_price_as_of) ?? now
                )
            }
            try? holdings.replace(accountId: account.id, with: positions)

            let value = plaidAccount.balances.current.map { Self.decimal(from: $0) }
                ?? positions.reduce(Decimal.zero) { $0 + $1.value }
            try? valueSnapshots.save(
                AccountValueSnapshot(accountId: account.id, date: today, value: value, recordedAt: now)
            )
        }
    }

    /// Records today's Plaid-reported balance as an `AccountValueSnapshot` for
    /// every mapped account that none of the Item's `products` keeps current
    /// — making it market-valued, since nothing else would ever move its
    /// balance. An investment account is covered by Investments
    /// (`applyHoldings` records its value); any other by Transactions (its
    /// ledger). So a brokerage's cash account on an investments-only Item,
    /// and a brokerage shared through a bank's Transactions Item, both
    /// follow the bank's figure. Signed like `stampBalances` (debts
    /// negative). Internal for tests.
    func recordReportedValues(
        _ plaidAccounts: [PlaidAccount],
        connectionId: UUID,
        products: Set<PlaidProduct>,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let connectionLinks = (try? links.fetch(connectionId: connectionId)) ?? []
        let today = calendar.startOfDay(for: now)
        for plaidAccount in plaidAccounts where !Self.isCovered(plaidAccount, by: products) {
            guard let link = connectionLinks.first(where: { $0.plaidAccountId == plaidAccount.account_id }),
                  let rawBalance = plaidAccount.balances.current,
                  let account = try? accounts.fetch(id: link.cedarAccountId)
            else { continue }
            let magnitude = Self.decimal(from: rawBalance)
            let signed = account.type == .credit ? -magnitude : magnitude
            try? valueSnapshots.save(
                AccountValueSnapshot(accountId: account.id, date: today, value: signed, recordedAt: now)
            )
        }
    }

    /// Whether one of an Item's products moves this account's balance:
    /// Investments for an investment account, Transactions for any other.
    static func isCovered(_ account: PlaidAccount, by products: Set<PlaidProduct>) -> Bool {
        account.type == "investment" ? products.contains(.investments) : products.contains(.transactions)
    }

    /// Full-precision conversion for quantities and unit prices — fractional
    /// shares and sub-cent fund prices don't fit `decimal(from:)`'s two
    /// places. Swift's shortest round-trip description avoids binary noise.
    private static func preciseDecimal(from double: Double) -> Decimal {
        Decimal(string: "\(double)") ?? Decimal(double)
    }

    // MARK: - Finalization

    private func finish(
        _ connection: PlaidConnection,
        with report: SyncReport,
        error message: String
    ) -> SyncReport {
        var working = connection
        working.syncStatus = .error
        working.lastErrorMessage = message
        try? connections.save(working)
        var result = report
        result.error = message
        return result
    }
}

// MARK: - Helpers

private extension String {
    /// `nil` when the string is empty or whitespace-only. Used so that a
    /// blank `merchant_name` falls through to the transaction's `name`.
    var nilIfBlank: String? {
        let trimmed = self.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : self
    }
}

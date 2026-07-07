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

    init(
        api: PlaidAPIClient,
        keychain: PlaidKeychainService,
        connections: PlaidConnectionRepositoryProtocol,
        links: PlaidAccountLinkRepositoryProtocol,
        accounts: AccountRepositoryProtocol,
        transactions: TransactionRepositoryProtocol,
        rules: RuleRepositoryProtocol,
        tags: TagRepositoryProtocol,
        categories: CategoryRepositoryProtocol
    ) {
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

        guard let accessToken = keychain.getAccessToken(keychainTag: working.keychainTag) else {
            return finish(working, with: report, error: "Missing access token in Keychain")
        }

        // Cache the rule list once per sync — rules rarely change mid-sync
        // and re-fetching for every page would be wasteful.
        let activeRules = (try? rules.fetchActive()) ?? []

        var cursor = working.cursor
        do {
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

        // Live category ids, fetched once per page. Both pipeline layers guard
        // against this set, so a category the user has deleted degrades to "no
        // suggestion" rather than a dangling categoryId. See CategorizationPipeline.
        let existingCategoryIds = Set(((try? categories.fetchAll()) ?? []).map(\.id))

        // ---- added ----
        for plaidTxn in page.added {
            guard let link = try links.fetch(plaidAccountId: plaidTxn.account_id) else {
                report.skipped += 1
                #if DEBUG
                print("[PlaidSync] skip added — no mapping for account \(plaidTxn.account_id)")
                #endif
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
            let (toSave, tagIds) = CategorizationPipeline.run(
                txn, rules: activeRules, validCategoryIds: existingCategoryIds)
            try transactions.save(toSave)
            if !tagIds.isEmpty {
                try tags.setTags(tagIds, for: toSave.id)
            }
            report.added += 1
        }

        // ---- modified ----
        for plaidTxn in page.modified {
            guard let link = try links.fetch(plaidAccountId: plaidTxn.account_id) else {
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
                let (toSave, tagIds) = CategorizationPipeline.run(
                    txn, rules: activeRules, validCategoryIds: existingCategoryIds)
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
            if let existing = try transactions.fetch(plaidTransactionId: plaidRemoved.transaction_id) {
                // If this row was one leg of a transfer, un-pair its partner(s)
                // first — otherwise the survivor lingers flagged as a transfer
                // with nothing to net against, quietly excluded from spending.
                if let pairId = existing.transferPairId {
                    for var leg in try transactions.fetchTransfer(pairId: pairId) where leg.id != existing.id {
                        leg.transferPairId = nil
                        try transactions.save(leg)
                    }
                }
                try transactions.delete(id: existing.id)
                report.removed += 1
            }
        }

        return report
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
        let candidates = ((try? transactions.fetchAll(filter: TransactionFilter())) ?? [])
            .filter {
                $0.importSource == "plaid"
                    && $0.transferPairId == nil
                    && Self.isAutoPairable($0.plaidCategory)
            }
        guard !candidates.isEmpty else { return }

        for (out, inflow) in Self.matchTransferPairs(candidates, windowDays: Self.transferMatchWindowDays) {
            let pairId = UUID()
            var outLeg = out
            var inLeg = inflow
            outLeg.transferPairId = pairId
            inLeg.transferPairId = pairId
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
    /// 2. **Rules that have since tightened** — a two-legged, equal-magnitude,
    ///    all-Plaid pair (the automatic matcher's signature) whose categories no
    ///    longer pass `isAutoPairable` — e.g. a Zelle send or wire the old,
    ///    broader gate matched. Un-paired so it counts as spending again;
    ///    `pairTransfers` won't re-pair it because the category is now excluded.
    ///
    /// Deliberately conservative: unequal-magnitude pairs (cross-currency),
    /// pairs with any non-Plaid leg, and pairs of three-plus legs are all left
    /// untouched, so a deliberate manual `MarkTransferUseCase` pairing is never
    /// second-guessed. Idempotent — a healthy pair is inspected and left as-is.
    /// Internal (not private) so the reconciliation path can be unit-tested.
    func reconcileTransferPairs() {
        let paired = ((try? transactions.fetchAll(filter: TransactionFilter())) ?? [])
            .filter { $0.transferPairId != nil }
        let byPair = Dictionary(grouping: paired, by: { $0.transferPairId! })

        for (_, legs) in byPair {
            let unlink: Bool
            if legs.count < 2 {
                unlink = true  // orphaned — broken regardless of how it was made
            } else if legs.count == 2,
                      legs.allSatisfy({ $0.importSource == "plaid" }),
                      abs(legs[0].amount) == abs(legs[1].amount) {
                unlink = !legs.allSatisfy { Self.isAutoPairable($0.plaidCategory) }
            } else {
                unlink = false  // manual / cross-currency / multi-leg — leave alone
            }
            guard unlink else { continue }
            for leg in legs {
                var cleared = leg
                cleared.transferPairId = nil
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
    /// accounts, and posting dates within `windowDays`. Each outflow takes the
    /// *nearest-dated* still-unused inflow, so within a cluster of equal-amount
    /// legs (e.g. several round-number transfers in one week) each outflow pairs
    /// with the closest counter-leg rather than the earliest. No IO — exposed
    /// for tests.
    static func matchTransferPairs(
        _ candidates: [Transaction],
        windowDays: Int
    ) -> [(Transaction, Transaction)] {
        // Bucket by absolute amount so matching is near-linear: only legs of
        // equal magnitude can pair. Plaid amounts are 2dp and opposite legs
        // share an exact magnitude, so Decimal keys compare cleanly.
        var byMagnitude: [Decimal: [Transaction]] = [:]
        for txn in candidates {
            byMagnitude[abs(txn.amount), default: []].append(txn)
        }

        let window = TimeInterval(windowDays * 24 * 60 * 60)
        var pairs: [(Transaction, Transaction)] = []
        for (_, group) in byMagnitude {
            let outflows = group.filter { $0.amount < 0 }.sorted { $0.date < $1.date }
            let inflows = group.filter { $0.amount > 0 }.sorted { $0.date < $1.date }
            var usedInflows = Set<UUID>()
            for out in outflows {
                let eligible = inflows.filter { inflow in
                    !usedInflows.contains(inflow.id)
                        && inflow.accountId != out.accountId
                        && abs(inflow.date.timeIntervalSince(out.date)) <= window
                }
                guard let match = eligible.min(by: {
                    abs($0.date.timeIntervalSince(out.date)) < abs($1.date.timeIntervalSince(out.date))
                }) else { continue }
                usedInflows.insert(match.id)
                pairs.append((out, match))
            }
        }
        return pairs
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
            id: UUID(),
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

    private static func parseDate(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: string)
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

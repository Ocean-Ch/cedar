import Foundation

/// Orchestrates Plaid → Cedar transaction sync (Flow C).
///
/// For each `PlaidConnection`, paginates `/transactions/sync` until
/// `has_more == false`, applying `added` / `modified` / `removed` lists
/// per the spec: new transactions run through the rule engine and land
/// flagged `needsReview = true`; modified rows only update sync-managed
/// fields (`amount`, `date`, `merchant`, `isPending`); removed rows are
/// soft-deleted with a `"[Removed by bank]"` note.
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

    init(
        api: PlaidAPIClient,
        keychain: PlaidKeychainService,
        connections: PlaidConnectionRepositoryProtocol,
        links: PlaidAccountLinkRepositoryProtocol,
        accounts: AccountRepositoryProtocol,
        transactions: TransactionRepositoryProtocol,
        rules: RuleRepositoryProtocol,
        tags: TagRepositoryProtocol
    ) {
        self.api = api
        self.keychain = keychain
        self.connections = connections
        self.links = links
        self.accounts = accounts
        self.transactions = transactions
        self.rules = rules
        self.tags = tags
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

    private struct PageReport {
        var added = 0
        var modified = 0
        var removed = 0
        var skipped = 0
    }

    private func applyPage(
        _ page: SyncTransactionsResponse,
        rules activeRules: [Rule]
    ) throws -> PageReport {
        var report = PageReport()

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

            let cedarAccount = try? accountForLink(link)
            let txn = makeTransaction(
                from: plaidTxn,
                cedarAccountId: link.cedarAccountId,
                cedarAccount: cedarAccount
            )
            let (mutated, tagIds) = RuleEngine.apply(activeRules, to: txn)
            // Plaid imports always land in the review queue, even when a
            // rule matched — the user confirms the categorization.
            var toSave = mutated
            toSave.needsReview = true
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
                let cedarAccount = try? accountForLink(link)
                let derivedAmount = signedAmount(from: plaidTxn.amount, cedarAccount: cedarAccount)
                let derivedDate = Self.parseDate(plaidTxn.authorized_date ?? plaidTxn.date) ?? existing.date
                let derivedMerchant = plaidTxn.merchant_name?.nilIfBlank ?? plaidTxn.name
                existing.amount = derivedAmount
                existing.date = derivedDate
                existing.merchant = derivedMerchant
                existing.isPending = plaidTxn.pending
                try transactions.save(existing)
                report.modified += 1
            } else {
                // Treat as new — matches spec's "if not found: treat as new".
                let cedarAccount = try? accountForLink(link)
                let txn = makeTransaction(
                    from: plaidTxn,
                    cedarAccountId: link.cedarAccountId,
                    cedarAccount: cedarAccount
                )
                let (mutated, tagIds) = RuleEngine.apply(activeRules, to: txn)
                var toSave = mutated
                toSave.needsReview = true
                try transactions.save(toSave)
                if !tagIds.isEmpty {
                    try tags.setTags(tagIds, for: toSave.id)
                }
                report.added += 1
            }
        }

        // ---- removed ----
        for plaidRemoved in page.removed {
            if var existing = try transactions.fetch(plaidTransactionId: plaidRemoved.transaction_id) {
                existing.isPending = false
                let marker = "[Removed by bank]"
                if let existingNote = existing.note, !existingNote.isEmpty {
                    if !existingNote.contains(marker) {
                        existing.note = existingNote + "\n" + marker
                    }
                } else {
                    existing.note = marker
                }
                try transactions.save(existing)
                report.removed += 1
            }
        }

        return report
    }

    // MARK: - Mapping helpers

    /// Translates a `PlaidTransaction` into a Cedar `Transaction`. Sign
    /// convention follows the spec: Plaid reports positive = debit /
    /// negative = credit; Cedar's positive = income / negative = expense.
    /// For depository accounts we therefore negate. For credit-card
    /// accounts the spec calls for a second negation (i.e. keep Plaid's
    /// sign) so that charges land positive in Cedar — the natural reading
    /// when the credit account balance represents "amount owed".
    private func makeTransaction(
        from plaidTxn: PlaidTransaction,
        cedarAccountId: UUID,
        cedarAccount: Account?
    ) -> Transaction {
        let date = Self.parseDate(plaidTxn.authorized_date ?? plaidTxn.date) ?? Date()
        let merchant = plaidTxn.merchant_name?.nilIfBlank ?? plaidTxn.name
        return Transaction(
            id: UUID(),
            createdAt: Date(),
            accountId: cedarAccountId,
            amount: signedAmount(from: plaidTxn.amount, cedarAccount: cedarAccount),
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
            needsReview: true
        )
    }

    private func signedAmount(from plaidAmount: Double, cedarAccount: Account?) -> Decimal {
        let raw = Self.decimal(from: plaidAmount)
        if cedarAccount?.type == .credit {
            // "Negate if credit account type" — i.e. keep Plaid's sign,
            // so a charge lands positive in Cedar and a payment negative.
            return raw
        }
        // Depository / cash / investment: negate so a Plaid debit becomes
        // a negative Cedar expense.
        return -raw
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

    private func accountForLink(_ link: PlaidAccountLink) throws -> Account? {
        try accounts.fetch(id: link.cedarAccountId)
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

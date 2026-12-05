import Foundation

/// Data access contract for transactions. No business logic — persistence only.
protocol TransactionRepositoryProtocol {
    func fetchAll(filter: TransactionFilter) throws -> [Transaction]
    func fetch(id: UUID) throws -> Transaction?
    func save(_ transaction: Transaction) throws
    func saveAll(_ transactions: [Transaction]) throws
    func delete(id: UUID) throws
    /// Deletes every transaction belonging to the given account. Used when
    /// an account is cascade-deleted; cheaper than a fetch-then-delete loop.
    func deleteAll(accountId: UUID) throws
    /// Raw single-currency expense sum for a category (SQL-side, transfers
    /// excluded). Does NOT convert currencies, so callers spanning multiple
    /// account currencies should use `BudgetSummaryCalculator.convertedSpend`
    /// instead — which is what the budget use cases now do.
    func sumSpending(categoryId: UUID, interval: DateInterval) throws -> Decimal
    func fetchTransfer(pairId: UUID) throws -> [Transaction]
    /// Looks up a transaction by its Plaid identifier. Used by sync to
    /// dedupe added rows and to find the row for modified/removed entries.
    func fetch(plaidTransactionId: String) throws -> Transaction?
    /// Whether a Plaid-imported row with this id was deleted (by the user,
    /// here or on another device). The Plaid sync won't re-import it.
    func wasDeleted(id: UUID) throws -> Bool
    /// Clears that record, for deletions that aren't the user's choice (a
    /// bank `removed`, whose posted replacement may reuse the id).
    func forgetDeletion(id: UUID) throws
}

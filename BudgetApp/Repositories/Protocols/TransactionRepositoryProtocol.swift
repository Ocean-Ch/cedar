import Foundation

/// Data access contract for transactions. No business logic — persistence only.
protocol TransactionRepositoryProtocol {
    func fetchAll(filter: TransactionFilter) throws -> [Transaction]
    func fetch(id: UUID) throws -> Transaction?
    func save(_ transaction: Transaction) throws
    func saveAll(_ transactions: [Transaction]) throws
    func delete(id: UUID) throws
    func sumSpending(categoryId: UUID, interval: DateInterval) throws -> Decimal
    func fetchTransfer(pairId: UUID) throws -> [Transaction]
}

import Foundation

/// Returns transactions matching the given filter.
struct GetTransactionsUseCase {

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    func execute(filter: TransactionFilter) throws -> [Transaction] {
        try transactions.fetchAll(filter: filter)
    }
}

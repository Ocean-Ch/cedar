import Foundation

/// Deletes specific duplicate-import rows by id.
///
/// Unlike `DeleteTransactionUseCase`, this does **not** cascade to a transfer
/// pair: a duplicate leg is often paired to the very copy we're keeping, so
/// only the exact rows passed in are removed.
struct RemoveDuplicateImportsUseCase {

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    func execute(ids: [UUID]) throws {
        for id in ids {
            try transactions.delete(id: id)
        }
    }
}

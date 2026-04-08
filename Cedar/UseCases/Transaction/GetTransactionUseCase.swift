import Foundation

/// Fetches a single transaction by ID. Throws notFound if it does not exist.
struct GetTransactionUseCase {

    struct Input {
        var id: UUID
    }

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    func execute(_ input: Input) throws -> Transaction {
        guard let transaction = try transactions.fetch(id: input.id) else {
            throw AppError.notFound
        }
        return transaction
    }
}

import Foundation

/// Deletes a tag, removing it from all transactions first.
struct DeleteTagUseCase {

    struct Input {
        var id: UUID
    }

    private let tags: TagRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol

    init(tags: TagRepositoryProtocol, transactions: TransactionRepositoryProtocol) {
        self.tags = tags
        self.transactions = transactions
    }

    func execute(_ input: Input) throws {
        guard try tags.fetch(id: input.id) != nil else {
            throw AppError.notFound
        }
        let tagged = try transactions.fetchAll(filter: TransactionFilter(tagId: input.id))
        for transaction in tagged {
            let currentTags = try tags.fetchTags(for: transaction.id)
            let remaining = currentTags.filter { $0.id != input.id }.map { $0.id }
            try tags.setTags(remaining, for: transaction.id)
        }
        try tags.delete(id: input.id)
    }
}

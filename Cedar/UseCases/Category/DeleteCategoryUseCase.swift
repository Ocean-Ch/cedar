import Foundation

/// Deletes a category, reassigning its transactions to another category first.
///
/// System categories may be deleted — users can re-add them via
/// `RestoreSystemCategoriesUseCase`, which re-inserts any missing defaults.
struct DeleteCategoryUseCase {

    struct Input {
        var id: UUID
        var reassignTo: UUID?
    }

    private let categories: CategoryRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol

    init(categories: CategoryRepositoryProtocol, transactions: TransactionRepositoryProtocol) {
        self.categories = categories
        self.transactions = transactions
    }

    func execute(_ input: Input) throws {
        guard (try categories.fetch(id: input.id)) != nil else {
            throw AppError.notFound
        }

        let affected = try transactions.fetchAll(filter: TransactionFilter(categoryId: input.id))
        for var transaction in affected {
            transaction.categoryId = input.reassignTo
            try transactions.save(transaction)
        }

        try categories.delete(id: input.id)
    }
}

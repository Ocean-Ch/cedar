import Foundation

/// Deletes a category, reassigning its transactions to another category first.
/// Fails if the category is a system category.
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
        guard let category = try categories.fetch(id: input.id) else {
            throw AppError.notFound
        }
        guard !category.isSystem else {
            throw AppError.validationFailed("Cannot delete a system category")
        }

        let affected = try transactions.fetchAll(filter: TransactionFilter(categoryId: input.id))
        for var transaction in affected {
            transaction.categoryId = input.reassignTo
            try transactions.save(transaction)
        }

        try categories.delete(id: input.id)
    }
}

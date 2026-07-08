import Foundation

/// Deletes a category, reassigning its transactions to another category first,
/// and keeping rules consistent: a rule whose action targets the deleted
/// category is retargeted to `reassignTo` when given, otherwise deactivated —
/// never silently deleted, so the Rules screen can surface it as broken and
/// let the user retarget or remove it deliberately.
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
    private let rules: RuleRepositoryProtocol

    init(
        categories: CategoryRepositoryProtocol,
        transactions: TransactionRepositoryProtocol,
        rules: RuleRepositoryProtocol
    ) {
        self.categories = categories
        self.transactions = transactions
        self.rules = rules
    }

    func execute(_ input: Input) throws {
        guard (try categories.fetch(id: input.id)) != nil else {
            throw AppError.notFound
        }

        let affected = try transactions.fetchAll(filter: TransactionFilter(categoryId: input.id))
        for var transaction in affected {
            transaction.categoryId = input.reassignTo
            if input.reassignTo == nil {
                // Now uncategorized: clear provenance and put it back in the
                // review backlog so the next backfill pass (or the user) can
                // place it again.
                transaction.categorySource = nil
                transaction.needsReview = true
            }
            try transactions.save(transaction)
        }

        for var rule in try rules.fetchAll() where rule.action == .setCategory(input.id) {
            if let target = input.reassignTo {
                rule.action = .setCategory(target)
            } else {
                rule.isActive = false
            }
            try rules.save(rule)
        }

        try categories.delete(id: input.id)
    }
}

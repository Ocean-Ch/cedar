import Foundation

/// Deletes a budget.
struct DeleteBudgetUseCase {

    struct Input {
        var id: UUID
    }

    private let budgets: BudgetRepositoryProtocol

    init(budgets: BudgetRepositoryProtocol) {
        self.budgets = budgets
    }

    func execute(_ input: Input) throws {
        guard try budgets.fetch(id: input.id) != nil else {
            throw AppError.notFound
        }
        try budgets.delete(id: input.id)
    }
}

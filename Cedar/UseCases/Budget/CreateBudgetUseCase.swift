import Foundation

/// Creates a new budget for a category. Fails if one already exists for that category.
struct CreateBudgetUseCase {

    struct Input {
        var categoryId: UUID
        var amount: Decimal
        var period: BudgetPeriod
        var startDate: Date
        var endDate: Date?
        var rollover: Bool
        var alertThreshold: Decimal
    }

    private let budgets: BudgetRepositoryProtocol

    init(budgets: BudgetRepositoryProtocol) {
        self.budgets = budgets
    }

    func execute(_ input: Input) throws -> Budget {
        guard input.amount > 0 else {
            throw AppError.validationFailed("Budget amount must be greater than zero")
        }
        guard input.alertThreshold >= 0 && input.alertThreshold <= 1 else {
            throw AppError.validationFailed("Alert threshold must be between 0 and 1")
        }
        if input.period == .custom {
            guard let endDate = input.endDate, endDate > input.startDate else {
                throw AppError.validationFailed("Custom budgets require an end date after the start date")
            }
        }
        if try budgets.fetch(categoryId: input.categoryId) != nil {
            throw AppError.validationFailed("A budget already exists for this category")
        }

        let budget = Budget(
            id: UUID(),
            createdAt: Date(),
            categoryId: input.categoryId,
            amount: input.amount,
            period: input.period,
            startDate: input.startDate,
            endDate: input.endDate,
            rollover: input.rollover,
            alertThreshold: input.alertThreshold
        )

        try budgets.save(budget)
        return budget
    }
}

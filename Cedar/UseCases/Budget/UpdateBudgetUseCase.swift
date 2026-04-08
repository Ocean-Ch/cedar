import Foundation

/// Updates mutable fields on an existing budget.
struct UpdateBudgetUseCase {

    struct Input {
        var id: UUID
        var amount: Decimal?
        var period: BudgetPeriod?
        var rollover: Bool?
        var alertThreshold: Decimal?
    }

    private let budgets: BudgetRepositoryProtocol

    init(budgets: BudgetRepositoryProtocol) {
        self.budgets = budgets
    }

    func execute(_ input: Input) throws -> Budget {
        guard var budget = try budgets.fetch(id: input.id) else {
            throw AppError.notFound
        }
        if let amount = input.amount {
            guard amount > 0 else {
                throw AppError.validationFailed("Budget amount must be greater than zero")
            }
            budget.amount = amount
        }
        if let period = input.period {
            budget.period = period
        }
        if let rollover = input.rollover {
            budget.rollover = rollover
        }
        if let threshold = input.alertThreshold {
            guard threshold >= 0 && threshold <= 1 else {
                throw AppError.validationFailed("Alert threshold must be between 0 and 1")
            }
            budget.alertThreshold = threshold
        }

        try budgets.save(budget)
        return budget
    }
}

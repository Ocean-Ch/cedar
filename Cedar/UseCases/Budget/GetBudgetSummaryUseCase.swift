import Foundation

/// Returns a spending summary for a single budget as of the given date.
struct GetBudgetSummaryUseCase {

    struct Input {
        var categoryId: UUID
        var asOf: Date
    }

    private let budgets: BudgetRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol

    init(budgets: BudgetRepositoryProtocol, transactions: TransactionRepositoryProtocol) {
        self.budgets = budgets
        self.transactions = transactions
    }

    func execute(_ input: Input) throws -> BudgetSummary {
        guard let budget = try budgets.fetch(categoryId: input.categoryId) else {
            throw AppError.notFound
        }
        let interval = BudgetSummaryCalculator.interval(for: budget, asOf: input.asOf)
        let spent = try transactions.sumSpending(categoryId: budget.categoryId, interval: interval)
        return BudgetSummaryCalculator.summarize(budget: budget, spent: spent)
    }
}

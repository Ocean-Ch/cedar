import Foundation

/// Returns spending summaries for all budgets as of the given date.
struct GetAllBudgetSummariesUseCase {

    struct Input {
        var asOf: Date
    }

    private let budgets: BudgetRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol

    init(budgets: BudgetRepositoryProtocol, transactions: TransactionRepositoryProtocol) {
        self.budgets = budgets
        self.transactions = transactions
    }

    func execute(_ input: Input) throws -> [BudgetSummary] {
        try budgets.fetchAll().map { budget in
            let interval = BudgetSummaryCalculator.interval(for: budget, asOf: input.asOf)
            let spent = try transactions.sumSpending(categoryId: budget.categoryId, interval: interval)
            return BudgetSummaryCalculator.summarize(budget: budget, spent: spent)
        }
    }
}

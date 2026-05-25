import Foundation

/// Returns budget vs. actual spending for all categories with budgets.
struct GetBudgetVsActualUseCase {

    struct BudgetVsActual {
        var category: Category
        var budgeted: Decimal
        var actual: Decimal
        var delta: Decimal
    }

    struct Input {
        var asOf: Date
    }

    private let budgets: BudgetRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol
    private let categories: CategoryRepositoryProtocol

    init(
        budgets: BudgetRepositoryProtocol,
        transactions: TransactionRepositoryProtocol,
        categories: CategoryRepositoryProtocol
    ) {
        self.budgets = budgets
        self.transactions = transactions
        self.categories = categories
    }

    func execute(_ input: Input) throws -> [BudgetVsActual] {
        var results: [BudgetVsActual] = []
        for budget in try budgets.fetchAll() {
            guard let category = try categories.fetch(id: budget.categoryId) else { continue }
            let interval = BudgetSummaryCalculator.interval(for: budget, asOf: input.asOf)
            let spent = try transactions.sumSpending(categoryId: budget.categoryId, interval: interval)
            let summary = BudgetSummaryCalculator.summarize(budget: budget, spent: spent)
            results.append(BudgetVsActual(
                category: category,
                budgeted: budget.amount,
                actual: summary.spent,
                delta: budget.amount - summary.spent
            ))
        }
        return results
    }
}

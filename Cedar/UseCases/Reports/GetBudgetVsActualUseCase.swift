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
        let allBudgets = try budgets.fetchAll()
        let summaryUseCase = GetBudgetSummaryUseCase(budgets: budgets, transactions: transactions)

        var results: [BudgetVsActual] = []
        for budget in allBudgets {
            guard let category = try categories.fetch(id: budget.categoryId) else { continue }
            let summary = try summaryUseCase.execute(
                GetBudgetSummaryUseCase.Input(categoryId: budget.categoryId, asOf: input.asOf)
            )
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

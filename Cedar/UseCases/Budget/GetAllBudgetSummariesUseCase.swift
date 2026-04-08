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

    func execute(_ input: Input) throws -> [GetBudgetSummaryUseCase.Output] {
        let allBudgets = try budgets.fetchAll()
        let summaryUseCase = GetBudgetSummaryUseCase(budgets: budgets, transactions: transactions)
        return try allBudgets.map { budget in
            try summaryUseCase.execute(GetBudgetSummaryUseCase.Input(categoryId: budget.categoryId, asOf: input.asOf))
        }
    }
}

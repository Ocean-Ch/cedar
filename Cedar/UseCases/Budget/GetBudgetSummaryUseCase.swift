import Foundation

/// Returns a spending summary for a single budget as of the given date.
struct GetBudgetSummaryUseCase {

    struct Input {
        var categoryId: UUID
        var asOf: Date
    }

    private let budgets: BudgetRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol
    private let accounts: AccountRepositoryProtocol

    init(
        budgets: BudgetRepositoryProtocol,
        transactions: TransactionRepositoryProtocol,
        accounts: AccountRepositoryProtocol
    ) {
        self.budgets = budgets
        self.transactions = transactions
        self.accounts = accounts
    }

    func execute(_ input: Input) throws -> BudgetSummary {
        guard let budget = try budgets.fetch(categoryId: input.categoryId) else {
            throw AppError.notFound
        }
        let interval = BudgetSummaryCalculator.interval(for: budget, asOf: input.asOf)
        let currencyByAccount = Dictionary(
            try accounts.fetchAll().map { ($0.id, $0.currency) },
            uniquingKeysWith: { first, _ in first }
        )
        let txns = try transactions.fetchAll(
            filter: TransactionFilter(categoryId: budget.categoryId, interval: interval)
        )
        let spent = BudgetSummaryCalculator.convertedSpend(
            transactions: txns, currencyByAccount: currencyByAccount
        )
        return BudgetSummaryCalculator.summarize(budget: budget, spent: spent)
    }
}

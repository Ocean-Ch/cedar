import Foundation

/// Returns a spending summary for a single budget as of the given date.
struct GetBudgetSummaryUseCase {

    struct Input {
        var categoryId: UUID
        var asOf: Date
    }

    struct Output {
        var budget: Budget
        var spent: Decimal
        var remaining: Decimal
        var percentUsed: Decimal
        var isOverBudget: Bool
    }

    private let budgets: BudgetRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol

    init(budgets: BudgetRepositoryProtocol, transactions: TransactionRepositoryProtocol) {
        self.budgets = budgets
        self.transactions = transactions
    }

    func execute(_ input: Input) throws -> Output {
        guard let budget = try budgets.fetch(categoryId: input.categoryId) else {
            throw AppError.notFound
        }
        let interval = currentInterval(for: budget, asOf: input.asOf)
        let spent = try transactions.sumSpending(categoryId: budget.categoryId, interval: interval)
        let spentAbs = abs(spent)
        let remaining = budget.amount - spentAbs
        let percentUsed = budget.amount > 0 ? (spentAbs / budget.amount) : Decimal(0)
        return Output(
            budget: budget,
            spent: spentAbs,
            remaining: remaining,
            percentUsed: percentUsed,
            isOverBudget: spentAbs > budget.amount
        )
    }

    // currentInterval returns the spending window for this budget
    // Either a full calendar month or week containing `asOf`, or the custom start/end range.
    private func currentInterval(for budget: Budget, asOf: Date) -> DateInterval {
        let calendar = Calendar.current
        switch budget.period {
        case .monthly:
            let start = calendar.date(from: calendar.dateComponents([.year, .month], from: asOf))!
            let end = calendar.date(byAdding: DateComponents(month: 1, second: -1), to: start)!
            return DateInterval(start: start, end: end)
        case .weekly:
            let weekday = calendar.component(.weekday, from: asOf)
            let daysFromStart = weekday - calendar.firstWeekday
            let start = calendar.date(byAdding: .day, value: -((daysFromStart + 7) % 7), to: calendar.startOfDay(for: asOf))!
            let end = calendar.date(byAdding: DateComponents(day: 7, second: -1), to: start)!
            return DateInterval(start: start, end: end)
        case .custom:
            let end = budget.endDate ?? asOf
            return DateInterval(start: budget.startDate, end: end)
        }
    }
}

import Foundation

// MARK: - BudgetSummaryCalculator
// Pure functions for budget summary math — the spending window for a
// given period and the BudgetSummary that drops out once the caller has
// fetched the spend total for that window. Stateless, no repository
// dependencies; lives in Helpers/ so any use case can share it without
// one use case calling another.

enum BudgetSummaryCalculator {

    /// The spending window this budget should be evaluated against, given a
    /// reference `asOf` date. Monthly and weekly snap to calendar boundaries
    /// containing `asOf`; custom uses the budget's stored start / end (with
    /// `asOf` standing in if no end is set).
    static func interval(for budget: Budget, asOf: Date, calendar: Calendar = AppPreferences.preferredCalendar) -> DateInterval {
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

    /// Whether a budget has anything to say about the month containing
    /// `asOf`. This month, always. Looking back, only a monthly budget lines
    /// up with a calendar month, and only from the month it was set in: a
    /// limit chosen in December wasn't broken in June.
    static func applies(
        _ budget: Budget, asOf: Date, now: Date = Date(),
        calendar: Calendar = AppPreferences.preferredCalendar
    ) -> Bool {
        if calendar.isDate(asOf, equalTo: now, toGranularity: .month) { return true }
        guard budget.period == .monthly else { return false }
        return MonthWindow.startOfMonth(budget.startDate, calendar: calendar)
            <= MonthWindow.startOfMonth(asOf, calendar: calendar)
    }

    /// Converted net spend (display currency) for a category's transactions
    /// within a window — the multi-currency replacement for the old SQL
    /// `sumSpending`. Each row is converted by its account's currency before
    /// summing, matched internal transfers are excluded, and a refund in the
    /// category takes money back off the budget (`CategoryNet`), floored at
    /// zero. A budget in one currency is measured against spend from any.
    /// Budgets carry no currency of their own, so per-currency mode doesn't
    /// apply here — spend is always folded into the display currency.
    static func convertedSpend(
        transactions: [Transaction],
        currencyByAccount: [UUID: String],
        display: String = AppPreferences.displayCurrencyCode,
        converter: CurrencyConverter = .shared
    ) -> Decimal {
        CategoryNet.floored(
            MoneyBreakdown.from(transactions, currencyByAccount: currencyByAccount, display: display) {
                CategoryNet.contribution(of: $0, kind: .expense)
            }.total(in: display, using: converter))
    }

    /// Assembles a `BudgetSummary` from a budget and a pre-fetched spend
    /// total. `spent` may be passed signed (expenses are stored negative);
    /// the calculator normalizes to the absolute spent magnitude.
    static func summarize(budget: Budget, spent: Decimal) -> BudgetSummary {
        let spentAbs = abs(spent)
        let remaining = budget.amount - spentAbs
        let percentUsed = budget.amount > 0 ? (spentAbs / budget.amount) : Decimal(0)
        return BudgetSummary(
            budget: budget,
            spent: spentAbs,
            remaining: remaining,
            percentUsed: percentUsed,
            isOverBudget: spentAbs > budget.amount
        )
    }
}

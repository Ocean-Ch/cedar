import Foundation

/// Every budget that has something to say about one month, and what the
/// monthly ones come to together.
struct BudgetOverview {

    struct Entry: Identifiable {
        let budget: Budget
        let pace: BudgetPace
        var id: UUID { budget.id }

        /// Share of the limit used; past 1 when over. For ordering.
        var utilization: Decimal { pace.limit > 0 ? pace.spent / pace.limit : 0 }
    }

    static let empty = BudgetOverview(entries: [], total: nil)

    /// Most used first, so an overspent budget leads.
    let entries: [Entry]
    /// The monthly budgets as one. A weekly or custom budget runs on its own
    /// clock, so adding it in would give a figure no window explains. Nil
    /// without a monthly budget.
    let total: BudgetPace?

    var over: [Entry] { entries.filter { $0.pace.state == .over } }
    /// False when a weekly or custom budget was left out of `total`.
    var totalCoversAll: Bool { entries.allSatisfy { $0.budget.period == .monthly } }

    private init(entries: [Entry], total: BudgetPace?) {
        self.entries = entries
        self.total = total
    }

    /// The moment to measure a month's budgets at: now for the current
    /// month, its last second for one that has closed.
    static func reference(
        forMonthContaining month: Date, now: Date = Date(),
        calendar: Calendar = AppPreferences.preferredCalendar
    ) -> Date {
        guard let end = calendar.dateInterval(of: .month, for: month)?.end else { return now }
        return min(now, end.addingTimeInterval(-1))
    }

    /// `summaries` must have been measured at `asOf` (see `reference`).
    init(
        summaries: [BudgetSummary], asOf: Date, now: Date = Date(),
        calendar: Calendar = AppPreferences.preferredCalendar
    ) {
        entries = summaries
            .filter { BudgetSummaryCalculator.applies($0.budget, asOf: asOf, now: now, calendar: calendar) }
            .map { Entry(budget: $0.budget, pace: BudgetPace(summary: $0, now: now, asOf: asOf, calendar: calendar)) }
            .sorted { $0.utilization > $1.utilization }

        let monthly = entries.filter { $0.budget.period == .monthly }
        total = monthly.first.map { first in
            BudgetPace(
                spent: monthly.reduce(0) { $0 + $1.pace.spent },
                limit: monthly.reduce(0) { $0 + $1.pace.limit },
                nearAt: 1,
                window: BudgetSummaryCalculator.interval(for: first.budget, asOf: asOf, calendar: calendar),
                now: now,
                calendar: calendar
            )
        }
    }
}

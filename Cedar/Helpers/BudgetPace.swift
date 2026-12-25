import Foundation

/// How a budget is doing, in the terms a person asks it: how much is left,
/// how long it has to last, and whether spending is ahead of the calendar.
/// Pure arithmetic over a `BudgetSummary` and the window it was measured in.
struct BudgetPace: Equatable {

    enum State: Equatable {
        case under
        /// Past the budget's own `alertThreshold`, but not over it.
        case near
        case over
    }

    let spent: Decimal
    let limit: Decimal
    let state: State
    /// How much of the window has gone by, 0…1. Nil once it has closed:
    /// "where today is" means nothing for a finished month.
    let elapsed: Double?
    /// Days the rest has to last, today included. 0 once the window closed.
    let daysLeft: Int

    /// Negative when over.
    var remaining: Decimal { limit - spent }

    /// What's left spread over the days left. Nil when there is nothing to
    /// spread: over budget, or the window has closed.
    var perDay: Decimal? {
        guard remaining > 0, daysLeft > 0 else { return nil }
        return remaining / Decimal(daysLeft)
    }

    init(
        summary: BudgetSummary,
        now: Date = Date(),
        asOf: Date? = nil,
        calendar: Calendar = AppPreferences.preferredCalendar
    ) {
        let window = BudgetSummaryCalculator.interval(for: summary.budget, asOf: asOf ?? now, calendar: calendar)
        self.init(
            spent: summary.spent,
            limit: summary.budget.amount,
            nearAt: summary.budget.alertThreshold,
            window: window,
            now: now,
            calendar: calendar
        )
    }

    init(
        spent: Decimal,
        limit: Decimal,
        nearAt: Decimal,
        window: DateInterval,
        now: Date,
        calendar: Calendar = AppPreferences.preferredCalendar
    ) {
        self.spent = spent
        self.limit = limit
        if spent > limit {
            state = .over
        } else if spent > 0, spent >= limit * nearAt {
            state = .near
        } else {
            state = .under
        }

        if now >= window.start, now <= window.end, window.duration > 0 {
            elapsed = now.timeIntervalSince(window.start) / window.duration
            let today = calendar.startOfDay(for: now)
            let lastDay = calendar.startOfDay(for: window.end)
            daysLeft = (calendar.dateComponents([.day], from: today, to: lastDay).day ?? 0) + 1
        } else {
            elapsed = nil
            daysLeft = 0
        }
    }
}

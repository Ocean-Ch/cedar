import Foundation

// MARK: - SpendComparison
// The period-over-period math behind the dashboard Spend panel's delta pill.
// Kept as a pure helper (no repository/currency access) so the date-window
// rules and the suppression rules are unit-testable without a database.
//
// Definition of "spend" lives in `GetSpendingByCategoryUseCase` — this helper
// only decides *which window* to compare against and *how* to phrase the delta.

enum SpendComparison {

    /// Result of comparing this month's spend-so-far against the same span last
    /// month. `increased == true` means more was spent — which the panel renders
    /// as an up arrow in the caution tint (spending up is the undesirable
    /// direction), inverting Net Worth's convention.
    struct Delta: Equatable {
        /// Signed, whole-percent label, e.g. `"+12%"` / `"-8%"`.
        let label: String
        /// True when current spend exceeds the prior period.
        let increased: Bool
    }

    /// The comparison window in the previous calendar month: the 1st of last
    /// month through the same day-of-month (and time-of-day) as `now`.
    ///
    /// Comparing a partial month against the prior month's *full* total would
    /// swing wildly at the start of every month, so the window is deliberately
    /// apples-to-apples. When last month is shorter than this one (e.g. `now` is
    /// Mar 31, but February has 28 days) Foundation's month arithmetic clamps
    /// the endpoint to the last valid day — so the window never spills into the
    /// current month.
    static func priorInterval(now: Date, calendar: Calendar = .current) -> DateInterval? {
        guard let thisMonth = calendar.dateInterval(of: .month, for: now),
              let prevMonthStart = calendar.date(byAdding: .month, value: -1, to: thisMonth.start),
              // `now` shifted back exactly one calendar month, day-clamped by Foundation.
              let priorEnd = calendar.date(byAdding: .month, value: -1, to: now),
              priorEnd >= prevMonthStart
        else { return nil }
        return DateInterval(start: prevMonthStart, end: priorEnd)
    }

    /// Phrases the delta between prior→current spend, or `nil` to suppress the
    /// pill. Suppressed when there's nothing meaningful to compare:
    ///   • `current == 0` — the zero-activity state ("$0 spent this month").
    ///   • `prior   == 0` — no prior baseline (new user / first month, or last
    ///     month simply had no tracked spend), so a percentage is undefined.
    static func delta(current: Decimal, prior: Decimal) -> Delta? {
        guard current > 0, prior > 0 else { return nil }
        let pct = (current - prior) / prior * 100
        let magnitude = NSDecimalNumber(decimal: pct).doubleValue
        let sign = pct >= 0 ? "+" : ""
        return Delta(
            label: "\(sign)\(String(format: "%.0f", magnitude))%",
            increased: pct > 0
        )
    }
}

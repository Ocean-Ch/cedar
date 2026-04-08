import Foundation

/// Generates occurrence dates for recurring transactions given a recurrence rule and start date.
/// Recurrence rule format: "daily", "weekly", "biweekly", "monthly", "yearly"
enum RecurrenceCalculator {

    /// Returns up to `count` occurrence dates starting from `startDate` based on the given rule.
    static func nextOccurrences(from startDate: Date, rule: String, count: Int) -> [Date] {
        guard count > 0 else { return [] }
        let calendar = Calendar.current
        let component: Calendar.Component
        let value: Int

        switch rule.lowercased() {
        case "daily":
            component = .day; value = 1
        case "weekly":
            component = .weekOfYear; value = 1
        case "biweekly":
            component = .weekOfYear; value = 2
        case "monthly":
            component = .month; value = 1
        case "yearly":
            component = .year; value = 1
        default:
            return []
        }

        var dates: [Date] = []
        var current = startDate
        for _ in 0..<count {
            guard let next = calendar.date(byAdding: component, value: value, to: current) else { break }
            dates.append(next)
            current = next
        }
        return dates
    }
}

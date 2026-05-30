import Foundation

// MARK: - WeekStart
// First day of the week. Threaded into budget weekly-period math via a
// `Calendar` whose `firstWeekday` is derived from this value.

enum WeekStart: String, Codable, CaseIterable, Identifiable {
    case sunday
    case monday

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sunday: return "Sunday"
        case .monday: return "Monday"
        }
    }

    /// 1 = Sunday, 2 = Monday — matches `Calendar.firstWeekday`.
    var calendarFirstWeekday: Int {
        switch self {
        case .sunday: return 1
        case .monday: return 2
        }
    }
}

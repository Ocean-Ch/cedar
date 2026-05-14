import Foundation

// MARK: - ChartRange
// Shared time-window enum for any chart or per-period stat. Used by the
// Dashboard's Net Worth selector and the Accounts page granularity selector
// so both surfaces speak the same "1M / 3M / 1Y / 5Y / All Time" language.

enum ChartRange: String, CaseIterable, Identifiable {
    case oneMonth
    case threeMonths
    case oneYear
    case fiveYears
    case allTime

    var id: String { rawValue }

    /// Long label for the picker pill — what the user clicks.
    var label: String {
        switch self {
        case .oneMonth:    "1M"
        case .threeMonths: "3M"
        case .oneYear:     "1Y"
        case .fiveYears:   "5Y"
        case .allTime:     "All Time"
        }
    }

    /// Short qualifier shown after a delta value to disambiguate the window,
    /// e.g. "+5.2% · 1M". Lowercased for `.allTime` to read naturally inline.
    var contextLabel: String {
        switch self {
        case .oneMonth:    "1M"
        case .threeMonths: "3M"
        case .oneYear:     "1Y"
        case .fiveYears:   "5Y"
        case .allTime:     "all-time"
        }
    }

    /// Range floor measured back from `referenceDate`. `.allTime` returns nil —
    /// callers clamp to the actual data start instead.
    func lowerBoundDate(from referenceDate: Date) -> Date? {
        let calendar = Calendar.current
        switch self {
        case .oneMonth:    return calendar.date(byAdding: .month, value: -1, to: referenceDate)
        case .threeMonths: return calendar.date(byAdding: .month, value: -3, to: referenceDate)
        case .oneYear:     return calendar.date(byAdding: .year,  value: -1, to: referenceDate)
        case .fiveYears:   return calendar.date(byAdding: .year,  value: -5, to: referenceDate)
        case .allTime:     return nil
        }
    }
}

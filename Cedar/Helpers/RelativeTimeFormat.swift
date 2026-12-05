import Foundation

// MARK: - RelativeTimeFormat
// One phrasing for "how long ago" across the app. A raw
// `RelativeDateTimeFormatter` reads a timestamp a beat in the future (a sync
// that finished between two clock reads) as "in 0 seconds", and a fresh one as
// "2 seconds ago" — noise either way. Anything inside the last minute, or
// ahead of now, is "just now".

enum RelativeTimeFormat {
    static func ago(
        _ date: Date,
        now: Date = Date(),
        unitsStyle: RelativeDateTimeFormatter.UnitsStyle = .full
    ) -> String {
        if now.timeIntervalSince(date) < 60 { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = unitsStyle
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

import Foundation

/// Pure month-navigation arithmetic shared by any surface that lets the user
/// browse one month at a time. No storage, no dependencies — just calendar math,
/// so it's unit-testable in isolation and reusable beyond the Categories page.
///
/// A "month anchor" is any `Date`; callers normalize to `startOfMonth` before
/// comparing. The month containing `now` keeps month-to-date semantics (window
/// end = `now`); earlier months use the full month.
enum MonthWindow {

    /// First instant of the calendar month containing `date`.
    static func startOfMonth(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// The spending window for the month containing `anchor`: month-to-date when
    /// that is the month containing `now`, otherwise the full month. The end is
    /// capped at `now` so the current (or a future) month never counts days that
    /// haven't happened yet.
    static func interval(
        forMonthContaining anchor: Date,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DateInterval {
        let month = calendar.dateInterval(of: .month, for: anchor)
            ?? DateInterval(start: startOfMonth(anchor, calendar: calendar), duration: 0)
        let end = min(now, month.end)
        // Guard against an anchor entirely in the future (end would precede start).
        let start = min(month.start, end)
        return DateInterval(start: start, end: end)
    }

    /// Clamp a month anchor into `[earliest, latest]`, comparing at month
    /// granularity. Both bounds are normalized to their month starts.
    static func clamp(
        _ anchor: Date,
        earliest: Date,
        latest: Date,
        calendar: Calendar = .current
    ) -> Date {
        let a = startOfMonth(anchor, calendar: calendar)
        let lo = startOfMonth(earliest, calendar: calendar)
        let hi = startOfMonth(latest, calendar: calendar)
        return min(max(a, lo), hi)
    }

    /// Step `anchor` by whole months (e.g. `-1` / `+1`), returning the month start.
    static func step(_ anchor: Date, by months: Int, calendar: Calendar = .current) -> Date {
        let start = startOfMonth(anchor, calendar: calendar)
        return calendar.date(byAdding: .month, value: months, to: start) ?? start
    }

    /// `true` when `anchor`'s month is strictly after `earliest`'s month.
    static func canStepBack(from anchor: Date, earliest: Date, calendar: Calendar = .current) -> Bool {
        startOfMonth(anchor, calendar: calendar) > startOfMonth(earliest, calendar: calendar)
    }

    /// `true` when `anchor`'s month is strictly before `latest`'s month.
    static func canStepForward(from anchor: Date, latest: Date, calendar: Calendar = .current) -> Bool {
        startOfMonth(anchor, calendar: calendar) < startOfMonth(latest, calendar: calendar)
    }

    /// Month-start anchors from `latest` down to `earliest`, inclusive, newest
    /// first — for a jump menu. Returns `[latest]` when the bounds invert.
    static func monthAnchors(earliest: Date, latest: Date, calendar: Calendar = .current) -> [Date] {
        var out: [Date] = []
        var cursor = startOfMonth(latest, calendar: calendar)
        let floor = startOfMonth(earliest, calendar: calendar)
        while cursor >= floor {
            out.append(cursor)
            guard let prev = calendar.date(byAdding: .month, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return out.isEmpty ? [startOfMonth(latest, calendar: calendar)] : out
    }
}

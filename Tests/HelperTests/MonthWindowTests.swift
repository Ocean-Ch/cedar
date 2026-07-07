import XCTest
@testable import Cedar

/// Pure month-navigation math behind the Categories page's month browser.
final class MonthWindowTests: XCTestCase {

    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        // Fixed, DST-agnostic calendar so the arithmetic is deterministic.
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
    }

    override func tearDown() { calendar = nil; super.tearDown() }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    // MARK: - startOfMonth

    func test_startOfMonth_normalizesToFirstInstant() {
        let start = MonthWindow.startOfMonth(date(2026, 7, 18, 14), calendar: calendar)
        XCTAssertEqual(start, date(2026, 7, 1))
    }

    // MARK: - interval

    func test_interval_currentMonth_isMonthToDate() {
        let now = date(2026, 7, 6, 12)
        let interval = MonthWindow.interval(forMonthContaining: now, now: now, calendar: calendar)
        XCTAssertEqual(interval.start, date(2026, 7, 1))
        XCTAssertEqual(interval.end, now) // capped at "now", not month end
    }

    func test_interval_pastMonth_isFullMonth() {
        let now = date(2026, 7, 6)
        let anchor = date(2026, 6, 15)
        let interval = MonthWindow.interval(forMonthContaining: anchor, now: now, calendar: calendar)
        XCTAssertEqual(interval.start, date(2026, 6, 1))
        XCTAssertEqual(interval.end, date(2026, 7, 1)) // exclusive end = next month start
    }

    func test_interval_futureMonth_collapsesToNow() {
        let now = date(2026, 7, 6)
        let interval = MonthWindow.interval(forMonthContaining: date(2026, 9, 3), now: now, calendar: calendar)
        // End capped at now; start never exceeds end.
        XCTAssertLessThanOrEqual(interval.start, interval.end)
        XCTAssertEqual(interval.end, now)
    }

    // MARK: - clamp / step

    func test_clamp_holdsWithinBounds() {
        let earliest = date(2026, 4, 1)
        let latest = date(2026, 7, 1)
        XCTAssertEqual(MonthWindow.clamp(date(2026, 2, 9), earliest: earliest, latest: latest, calendar: calendar), earliest)
        XCTAssertEqual(MonthWindow.clamp(date(2026, 9, 9), earliest: earliest, latest: latest, calendar: calendar), latest)
        XCTAssertEqual(MonthWindow.clamp(date(2026, 5, 20), earliest: earliest, latest: latest, calendar: calendar), date(2026, 5, 1))
    }

    func test_step_movesWholeMonths() {
        XCTAssertEqual(MonthWindow.step(date(2026, 1, 15), by: -1, calendar: calendar), date(2025, 12, 1))
        XCTAssertEqual(MonthWindow.step(date(2026, 12, 1), by: 1, calendar: calendar), date(2027, 1, 1))
    }

    // MARK: - canStep

    func test_canStep_disabledAtBounds() {
        let earliest = date(2026, 4, 1)
        let current = date(2026, 7, 1)
        XCTAssertFalse(MonthWindow.canStepBack(from: earliest, earliest: earliest, calendar: calendar))
        XCTAssertTrue(MonthWindow.canStepBack(from: date(2026, 5, 1), earliest: earliest, calendar: calendar))
        XCTAssertFalse(MonthWindow.canStepForward(from: current, latest: current, calendar: calendar))
        XCTAssertTrue(MonthWindow.canStepForward(from: date(2026, 6, 1), latest: current, calendar: calendar))
    }

    // MARK: - monthAnchors

    func test_monthAnchors_newestFirstInclusive() {
        let anchors = MonthWindow.monthAnchors(earliest: date(2026, 4, 20), latest: date(2026, 7, 6), calendar: calendar)
        XCTAssertEqual(anchors, [date(2026, 7, 1), date(2026, 6, 1), date(2026, 5, 1), date(2026, 4, 1)])
    }

    func test_monthAnchors_singleMonthWhenBoundsEqual() {
        let anchors = MonthWindow.monthAnchors(earliest: date(2026, 7, 9), latest: date(2026, 7, 1), calendar: calendar)
        XCTAssertEqual(anchors, [date(2026, 7, 1)])
    }
}

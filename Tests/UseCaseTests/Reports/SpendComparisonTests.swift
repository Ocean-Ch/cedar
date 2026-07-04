import XCTest
@testable import Cedar

/// Locks the Spend panel's period-over-period rules: the apples-to-apples
/// comparison window and the delta phrasing/suppression. A fixed UTC calendar
/// keeps the month arithmetic deterministic regardless of the runner's zone.
final class SpendComparisonTests: XCTestCase {

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = hour
        return utc.date(from: c)!
    }

    // MARK: - priorInterval

    /// Mid-month: 1st of last month through the same day-of-month/time as now.
    func test_priorInterval_midMonth_isSameSpanLastMonth() {
        let interval = SpendComparison.priorInterval(now: day(2026, 7, 15), calendar: utc)
        XCTAssertEqual(interval?.start, day(2026, 6, 1, hour: 0))
        XCTAssertEqual(interval?.end, day(2026, 6, 15))
    }

    /// When last month is shorter, the endpoint clamps to its last day rather
    /// than spilling into the current month (Mar 31 → Feb 28 in a common year).
    func test_priorInterval_clampsWhenPriorMonthShorter() {
        let interval = SpendComparison.priorInterval(now: day(2026, 3, 31), calendar: utc)
        XCTAssertEqual(interval?.start, day(2026, 2, 1, hour: 0))
        XCTAssertEqual(interval?.end, day(2026, 2, 28))
    }

    /// January compares against December of the previous year.
    func test_priorInterval_crossesYearBoundary() {
        let interval = SpendComparison.priorInterval(now: day(2026, 1, 10), calendar: utc)
        XCTAssertEqual(interval?.start, day(2025, 12, 1, hour: 0))
        XCTAssertEqual(interval?.end, day(2025, 12, 10))
    }

    // MARK: - delta

    func test_delta_increase_pointsUpWithPositiveSign() {
        let delta = SpendComparison.delta(current: 120, prior: 100)
        XCTAssertEqual(delta, .init(label: "+20%", increased: true))
    }

    func test_delta_decrease_pointsDownWithNegativeSign() {
        let delta = SpendComparison.delta(current: 80, prior: 100)
        XCTAssertEqual(delta, .init(label: "-20%", increased: false))
    }

    func test_delta_roundsToWholePercent() {
        // 1126 / 1000 → +12.6% → "+13%".
        let delta = SpendComparison.delta(current: 1126, prior: 1000)
        XCTAssertEqual(delta, .init(label: "+13%", increased: true))
    }

    /// Zero-activity month: nothing meaningful to compare → suppress the pill.
    func test_delta_suppressedWhenNoCurrentActivity() {
        XCTAssertNil(SpendComparison.delta(current: 0, prior: 100))
    }

    /// No prior baseline (new user / first month, or last month had no spend):
    /// a percentage is undefined → suppress rather than fabricate one.
    func test_delta_suppressedWhenNoPriorBaseline() {
        XCTAssertNil(SpendComparison.delta(current: 100, prior: 0))
    }
}

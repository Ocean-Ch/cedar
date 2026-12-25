import XCTest
@testable import Cedar

final class BudgetPaceTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func pace(
        spent: Decimal, limit: Decimal = 300, nearAt: Decimal = 0.8,
        asOf: Date? = nil, now: Date? = nil
    ) -> BudgetPace {
        let budget = Budget(
            id: UUID(), createdAt: date(2026, 12, 1), categoryId: UUID(), amount: limit,
            period: .monthly, startDate: date(2026, 12, 1), endDate: nil,
            rollover: false, alertThreshold: nearAt
        )
        return BudgetPace(
            summary: BudgetSummaryCalculator.summarize(budget: budget, spent: spent),
            now: now ?? date(2026, 12, 25), asOf: asOf, calendar: calendar
        )
    }

    func test_state_followsTheBudgetsOwnThreshold() {
        XCTAssertEqual(pace(spent: 249, nearAt: 0.8).state, .near)
        XCTAssertEqual(pace(spent: 249, nearAt: 0.9).state, .under)
    }

    func test_state_exactlyAtLimit_isNearNotOver() {
        XCTAssertEqual(pace(spent: 300).state, .near)
        XCTAssertEqual(pace(spent: 300.01).state, .over)
    }

    func test_state_withNothingSpentAndZeroThreshold_isUnder() {
        XCTAssertEqual(pace(spent: 0, nearAt: 0).state, .under)
    }

    func test_daysLeft_countsToday() {
        XCTAssertEqual(pace(spent: 0).daysLeft, 7)
        XCTAssertEqual(pace(spent: 0, now: date(2026, 12, 31, 23)).daysLeft, 1)
    }

    func test_perDay_spreadsWhatIsLeft() {
        XCTAssertEqual(pace(spent: 230).perDay, 10)
        XCTAssertNil(pace(spent: 301).perDay)
    }

    func test_closedMonth_hasNoTodayAndNoDaysLeft() {
        let november = pace(spent: 100, asOf: date(2026, 11, 30))
        XCTAssertNil(november.elapsed)
        XCTAssertEqual(november.daysLeft, 0)
        XCTAssertNil(november.perDay)
    }
}

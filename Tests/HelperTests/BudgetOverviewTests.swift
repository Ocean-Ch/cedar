import XCTest
@testable import Cedar

final class BudgetOverviewTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Toronto")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func summary(
        _ spent: Decimal, of limit: Decimal, period: BudgetPeriod = .monthly, start: Date? = nil
    ) -> BudgetSummary {
        BudgetSummaryCalculator.summarize(
            budget: Budget(
                id: UUID(), createdAt: date(2026, 12, 1), categoryId: UUID(), amount: limit,
                period: period, startDate: start ?? date(2026, 12, 1), endDate: nil,
                rollover: false, alertThreshold: 0.8
            ),
            spent: spent
        )
    }

    private func overview(_ summaries: [BudgetSummary], asOf: Date? = nil) -> BudgetOverview {
        let now = date(2026, 12, 25)
        return BudgetOverview(summaries: summaries, asOf: asOf ?? now, now: now, calendar: calendar)
    }

    func test_entries_multipleBudgets_mostUsedFirst() {
        let result = overview([summary(50, of: 100), summary(190, of: 100), summary(249, of: 240)])
        XCTAssertEqual(result.entries.map(\.pace.spent), [190, 249, 50])
        XCTAssertEqual(result.over.count, 2)
    }

    func test_total_someOverSomeUnder_nets() {
        let result = overview([summary(190, of: 100), summary(200, of: 650)])
        XCTAssertEqual(result.total?.remaining, 360)
        XCTAssertEqual(result.total?.state, .under)
        XCTAssertEqual(result.over.count, 1)
    }

    func test_total_withWeeklyBudget_leavesItOut() {
        let result = overview([summary(40, of: 100, period: .weekly), summary(200, of: 300)])
        XCTAssertEqual(result.total?.limit, 300)
        XCTAssertFalse(result.totalCoversAll)
        XCTAssertEqual(result.entries.count, 2)
    }

    func test_total_onlyWeeklyBudgets_isNil() {
        XCTAssertNil(overview([summary(40, of: 100, period: .weekly)]).total)
    }

    func test_entries_monthBeforeBudgetExisted_isEmpty() {
        let result = overview([summary(40, of: 100)], asOf: date(2026, 11, 30, 23))
        XCTAssertTrue(result.entries.isEmpty)
        XCTAssertNil(result.total)
    }

    func test_reference_pastMonth_isItsLastSecond() {
        let reference = BudgetOverview.reference(
            forMonthContaining: date(2026, 11, 1), now: date(2026, 12, 25), calendar: calendar
        )
        XCTAssertEqual(reference, date(2026, 12, 1, 0).addingTimeInterval(-1))
        XCTAssertEqual(
            BudgetOverview.reference(
                forMonthContaining: date(2026, 12, 1), now: date(2026, 12, 25), calendar: calendar
            ),
            date(2026, 12, 25)
        )
    }
}

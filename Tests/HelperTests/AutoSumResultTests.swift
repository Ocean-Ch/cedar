import XCTest
@testable import Cedar

final class AutoSumResultTests: XCTestCase {

    private typealias Figure = (id: AnyHashable, amount: Decimal, currency: String, tier: AutoSumTier)

    func testSumsSignedAmountsInOneCurrency() {
        let result = AutoSumResult(figures: [
            (id: 1, amount: Decimal(string: "-12.50")!, currency: "CAD", tier: .item),
            (id: 2, amount: Decimal(string: "-7.25")!, currency: "CAD", tier: .item),
            (id: 3, amount: 100, currency: "CAD", tier: .item),
        ] as [Figure])
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.totals.map(\.currency), ["CAD"])
        XCTAssertEqual(result.totals.first?.amount, Decimal(string: "80.25"))
        XCTAssertEqual(result.pasteboardText, "80.25")
    }

    func testKeepsCurrenciesApartInFirstSeenOrder() {
        let result = AutoSumResult(figures: [
            (id: "a", amount: 10, currency: "USD", tier: .item),
            (id: "b", amount: 5, currency: "CAD", tier: .item),
            (id: "c", amount: 1, currency: "USD", tier: .item),
        ] as [Figure])
        XCTAssertEqual(result.totals.map(\.currency), ["USD", "CAD"])
        XCTAssertEqual(result.totals.map(\.amount), [11, 5])
        XCTAssertEqual(result.pasteboardText, "11 USD\n5 CAD")
    }

    func testCountsAFigureOnceWhenCaughtTwice() {
        let result = AutoSumResult(figures: [
            (id: "txn", amount: -40, currency: "CAD", tier: .item),
            (id: "txn", amount: -40, currency: "CAD", tier: .item),
        ] as [Figure])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.totals.first?.amount, -40)
    }

    func testTotalsStepAsideWhenItemsAreCaught() {
        let result = AutoSumResult(figures: [
            (id: "card", amount: -100, currency: "CAD", tier: .total),
            (id: "row1", amount: -60, currency: "CAD", tier: .item),
            (id: "row2", amount: -40, currency: "CAD", tier: .item),
        ] as [Figure])
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.totals.first?.amount, -100)
    }

    func testTotalsCountWhenNothingElseIsCaught() {
        let result = AutoSumResult(figures: [
            (id: "a", amount: 300, currency: "CAD", tier: .total),
            (id: "b", amount: 200, currency: "CAD", tier: .total),
        ] as [Figure])
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.totals.first?.amount, 500)
    }

    func testRelativeTimeNeverReadsAsFuture() {
        let now = Date()
        XCTAssertEqual(RelativeTimeFormat.ago(now.addingTimeInterval(0.4), now: now), "just now")
        XCTAssertEqual(RelativeTimeFormat.ago(now.addingTimeInterval(-2), now: now), "just now")
        XCTAssertNotEqual(RelativeTimeFormat.ago(now.addingTimeInterval(-600), now: now), "just now")
    }
}

import XCTest
@testable import Cedar

final class AutoSumResultTests: XCTestCase {

    private func figure(
        _ id: AnyHashable, _ amount: Decimal, _ currency: String = "CAD",
        tier: AutoSumTier = .item, pair: AnyHashable? = nil
    ) -> AutoSumFigure {
        AutoSumFigure(id: id, amount: amount, currency: currency, tier: tier, transferPair: pair)
    }

    func testSumsSignedAmountsInOneCurrency() {
        let result = AutoSumResult(figures: [
            figure(1, Decimal(string: "-12.50")!),
            figure(2, Decimal(string: "-7.25")!),
            figure(3, 100),
        ])
        XCTAssertEqual(result.kind, .sum)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.totals.map(\.currency), ["CAD"])
        XCTAssertEqual(result.totals.first?.amount, Decimal(string: "80.25"))
        XCTAssertEqual(result.pasteboardText, "80.25")
    }

    func testKeepsCurrenciesApartInFirstSeenOrder() {
        let result = AutoSumResult(figures: [
            figure("a", 10, "USD"), figure("b", 5, "CAD"), figure("c", 1, "USD"),
        ])
        XCTAssertEqual(result.totals.map(\.currency), ["USD", "CAD"])
        XCTAssertEqual(result.totals.map(\.amount), [11, 5])
        XCTAssertEqual(result.pasteboardText, "11 USD\n5 CAD")
    }

    func testCountsAFigureOnceWhenCaughtTwice() {
        let result = AutoSumResult(figures: [figure("txn", -40), figure("txn", -40)])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.totals.first?.amount, -40)
    }

    func testTotalsStepAsideWhenItemsAreCaught() {
        let result = AutoSumResult(figures: [
            figure("card", -100, tier: .total), figure("row1", -60), figure("row2", -40),
        ])
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.totals.first?.amount, -100)
        XCTAssertEqual(result.countedIDs, ["row1", "row2"])
    }

    func testTotalsCountWhenNothingElseIsCaught() {
        let result = AutoSumResult(figures: [
            figure("a", 300, tier: .total), figure("b", 200, tier: .total),
        ])
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.totals.first?.amount, 500)
    }

    // MARK: - Transfers

    func testOnlyTransfersTotalWhatMovedNotZero() {
        let result = AutoSumResult(figures: [
            figure("out1", -500, pair: "p1"), figure("in1", 500, pair: "p1"),
            figure("out2", -750, pair: "p2"), figure("in2", 750, pair: "p2"),
        ])
        XCTAssertEqual(result.kind, .transfers)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.totals.first?.amount, 1250)
        XCTAssertEqual(result.countedIDs, ["out1", "in1", "out2", "in2"])
    }

    func testCrossCurrencyTransferReadsAsWhatLeft() {
        let result = AutoSumResult(figures: [
            figure("in", 1000, "USD", pair: "p"), figure("out", -1370, "CAD", pair: "p"),
        ])
        XCTAssertEqual(result.kind, .transfers)
        XCTAssertEqual(result.totals.map(\.currency), ["CAD"])
        XCTAssertEqual(result.totals.first?.amount, 1370)
    }

    func testLoneTransferLegsCountAsMoved() {
        let result = AutoSumResult(figures: [
            figure("in1", 200, pair: "p1"), figure("out2", -50, pair: "p2"),
        ])
        XCTAssertEqual(result.kind, .transfers)
        XCTAssertEqual(result.totals.first?.amount, 250)
    }

    func testMixedDragLeavesOutCompleteTransfers() {
        let result = AutoSumResult(figures: [
            figure("coffee", Decimal(string: "-7.52")!),
            figure("out", -1000, pair: "p"), figure("in", 1000, pair: "p"),
            figure("gas", Decimal(string: "-72.15")!),
            figure("lone", -300, pair: "q"),
        ])
        XCTAssertEqual(result.kind, .sum)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.totals.first?.amount, Decimal(string: "-379.67"))
        XCTAssertEqual(result.countedIDs, ["coffee", "gas", "lone"])
    }

    func testRelativeTimeNeverReadsAsFuture() {
        let now = Date()
        XCTAssertEqual(RelativeTimeFormat.ago(now.addingTimeInterval(0.4), now: now), "just now")
        XCTAssertEqual(RelativeTimeFormat.ago(now.addingTimeInterval(-2), now: now), "just now")
        XCTAssertNotEqual(RelativeTimeFormat.ago(now.addingTimeInterval(-600), now: now), "just now")
    }
}

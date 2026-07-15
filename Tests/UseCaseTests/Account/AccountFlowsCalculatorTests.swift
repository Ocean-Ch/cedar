import XCTest
@testable import Cedar

/// The identity every account card's numbers obey —
/// `liveBalance == startBalance + inflow − outflow + transfersNet` — and the
/// two components a card hides (`startBalance`, `transfersNet`) that explain
/// why IN − OUT rarely equals the balance.
final class AccountFlowsCalculatorTests: XCTestCase {

    private let account = UUID()
    private let now = Date()

    private func tx(_ amount: String, daysAgo: Int, pending: Bool = false, transfer: Bool = false) -> Transaction {
        Transaction(
            id: UUID(), createdAt: now, accountId: account,
            amount: Decimal(string: amount)!,
            date: Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!,
            merchant: "t",
            transferPairId: transfer ? UUID() : nil,
            isPending: pending)
    }

    /// 30-day window floor.
    private func windowStart() -> Date {
        Calendar.current.date(byAdding: .day, value: -30, to: now)!
    }

    func test_reconciles_balanceEqualsStartPlusFlows() {
        // In window: +200 deposit, −50 spend, +500 transfer in. liveBalance 1000.
        let txs = [tx("200", daysAgo: 5), tx("-50", daysAgo: 3), tx("500", daysAgo: 2, transfer: true)]
        let f = AccountFlowsCalculator.flows(
            liveBalance: 1000, transactions: txs,
            windowStart: windowStart(), referenceDate: now,
            includeTransfersInFlows: false)

        XCTAssertEqual(f.inflow, 200)
        XCTAssertEqual(f.outflow, 50)
        XCTAssertEqual(f.transfersNet, 500)
        XCTAssertEqual(f.startBalance, 350, "1000 − netInWindow(650)")
        XCTAssertEqual(f.startBalance + f.inflow - f.outflow + f.transfersNet, 1000)
    }

    func test_pendingExcludedFromFlows() {
        let txs = [tx("-100", daysAgo: 2), tx("-763", daysAgo: 1, pending: true)]
        let f = AccountFlowsCalculator.flows(
            liveBalance: 900, transactions: txs, windowStart: windowStart(), referenceDate: now)
        XCTAssertEqual(f.outflow, 100, "pending −763 must not count as outflow")
        XCTAssertEqual(f.startBalance, 1000, "posted net in window is −100")
    }

    func test_transferExcludedFromInOut_butInTransfersNet() {
        let txs = [tx("-300", daysAgo: 4, transfer: true)]
        let f = AccountFlowsCalculator.flows(
            liveBalance: 700, transactions: txs, windowStart: windowStart(), referenceDate: now,
            includeTransfersInFlows: false)
        XCTAssertEqual(f.inflow, 0)
        XCTAssertEqual(f.outflow, 0)
        XCTAssertEqual(f.transfersNet, -300)
    }

    func test_outOfWindowActivityFallsIntoStartBalance() {
        // A −400 spend 60 days ago is before the 30-day window floor.
        let txs = [tx("-400", daysAgo: 60), tx("100", daysAgo: 5)]
        let f = AccountFlowsCalculator.flows(
            liveBalance: 700, transactions: txs, windowStart: windowStart(), referenceDate: now)
        XCTAssertEqual(f.inflow, 100)
        XCTAssertEqual(f.outflow, 0, "the −400 is outside the window")
        XCTAssertEqual(f.startBalance, 600, "the −400 is baked into the start balance")
    }

    /// The Loan-from-Parents shape: repayments in, a draw out, purchases
    /// charged. Directions must stay gross — netting +8064.78 against −5000
    /// into a single "3064.78 in" is exactly the confusion this guards.
    func test_mixedDirectionTransfers_keptGrossPerDirection() {
        let txs = [
            tx("8064.78", daysAgo: 3, transfer: true),
            tx("-5000", daysAgo: 5, transfer: true),
            tx("-11702.24", daysAgo: 6),
        ]
        let f = AccountFlowsCalculator.flows(
            liveBalance: Decimal(string: "-8637.46")!, transactions: txs,
            windowStart: windowStart(), referenceDate: now,
            includeTransfersInFlows: false)
        XCTAssertEqual(f.transfersIn, Decimal(string: "8064.78")!)
        XCTAssertEqual(f.transfersOut, 5000)
        XCTAssertEqual(f.transfersNet, Decimal(string: "3064.78")!)
        XCTAssertEqual(f.startBalance + f.inflow - f.outflow + f.transfersNet, Decimal(string: "-8637.46")!)
    }

    /// Credit accounts fold inbound transfers into the "paid" chip — card
    /// payments are transfers from the user's own accounts, so excluding
    /// them would pin PAID at $0 forever. Outbound legs keep their own chip.
    func test_chipValues_creditFoldsInboundTransfersIntoPaid() {
        let stats = AccountPeriodStats(
            sparkline: [], inflow: 0, outflow: Decimal(string: "11702.24")!,
            transfersIn: Decimal(string: "8064.78")!, transfersOut: 5000,
            percentChange: nil)

        let credit = stats.chipValues(for: .credit)
        XCTAssertEqual(credit.inflow, Decimal(string: "8064.78")!, "repayments read as PAID")
        XCTAssertEqual(credit.outflow, Decimal(string: "11702.24")!)
        XCTAssertEqual(credit.transfersIn, 0, "folded into paid — no duplicate chip")
        XCTAssertEqual(credit.transfersOut, 5000, "the draw stays visible as ⇄ out")

        let chequing = stats.chipValues(for: .chequing)
        XCTAssertEqual(chequing.inflow, 0)
        XCTAssertEqual(chequing.transfersIn, Decimal(string: "8064.78")!)
        XCTAssertEqual(chequing.transfersOut, 5000)
    }

    func test_includeTransfersMode_foldsTransfersIntoFlows() {
        let txs = [tx("500", daysAgo: 2, transfer: true), tx("-50", daysAgo: 1)]
        let f = AccountFlowsCalculator.flows(
            liveBalance: 1000, transactions: txs, windowStart: windowStart(), referenceDate: now,
            includeTransfersInFlows: true)
        XCTAssertEqual(f.inflow, 500, "transfer counts as inflow when the user opts in")
        XCTAssertEqual(f.outflow, 50)
    }
}

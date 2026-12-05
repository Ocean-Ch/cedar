import XCTest
@testable import Cedar

/// The Transactions IN/OUT cards are net by category, like the category
/// reports: a payback filed under the category it offsets lowers OUT instead
/// of counting as money in.
final class NetFlowsTests: XCTestCase {

    private let checking = UUID()
    private let cadAccount = UUID()
    private let dining = UUID()
    private let transport = UUID()
    private let salary = UUID()

    private var kinds: [UUID: CategoryKind] {
        [dining: .expense, transport: .expense, salary: .income]
    }

    private var currencies: [UUID: String] {
        [checking: "USD", cadAccount: "CAD"]
    }

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func txn(_ amount: String, _ category: UUID?, account: UUID? = nil,
                     pair: UUID? = nil) -> Transaction {
        Transaction(id: UUID(), createdAt: Date(), accountId: account ?? checking,
                    amount: d(amount), date: Date(), merchant: "Row",
                    categoryId: category, transferPairId: pair)
    }

    private func totals(_ rows: [Transaction], includeTransfers: Bool = false) -> NetFlows.Totals {
        NetFlows.totals(rows, kindByCategory: kinds, currencyByAccount: currencies,
                        includeTransfers: includeTransfers, display: "USD")
    }

    private func sum(_ rows: [Transaction], in currency: String = "USD") -> Decimal {
        rows.filter { (currencies[$0.accountId] ?? "USD") == currency }.reduce(0) { $0 + $1.amount }
    }

    func testPaybackOnExpenseCategoryLowersOutInsteadOfRaisingIn() {
        let rows = [
            txn("-423.90", dining),
            txn("352.66", dining),     // friends sending their share back
            txn("5000", salary),
        ]
        let result = totals(rows)
        XCTAssertEqual(result.inflow.amount(in: "USD"), d("5000"))
        XCTAssertEqual(result.outflow.amount(in: "USD"), d("71.24"))
    }

    func testReversalOnIncomeCategoryLowersIn() {
        let result = totals([txn("5000", salary), txn("-200", salary)])
        XCTAssertEqual(result.inflow.amount(in: "USD"), d("4800"))
        XCTAssertEqual(result.outflow.amount(in: "USD"), 0)
    }

    func testUncategorizedRowsCountBySign() {
        let result = totals([txn("40", nil), txn("-12", nil)])
        XCTAssertEqual(result.inflow.amount(in: "USD"), d("40"))
        XCTAssertEqual(result.outflow.amount(in: "USD"), d("12"))
    }

    func testCategoryThatNoLongerExistsCountsBySign() {
        let result = totals([txn("25", UUID()), txn("-10", UUID())])
        XCTAssertEqual(result.inflow.amount(in: "USD"), d("25"))
        XCTAssertEqual(result.outflow.amount(in: "USD"), d("10"))
    }

    /// A payback whose charge falls outside the slice (e.g. last month) can
    /// outweigh the category: the excess shows as money in, never as
    /// negative spending.
    func testExcessPaybackMovesToIn() {
        let result = totals([txn("-20", transport), txn("204.78", transport)])
        XCTAssertEqual(result.inflow.amount(in: "USD"), d("184.78"))
        XCTAssertEqual(result.outflow.amount(in: "USD"), 0)
    }

    func testDifferenceAlwaysEqualsPlainSum() {
        let rows = [
            txn("-423.90", dining), txn("352.66", dining),
            txn("-20", transport), txn("204.78", transport),
            txn("5000", salary), txn("-200", salary),
            txn("40", nil), txn("-12", nil),
        ]
        let result = totals(rows)
        XCTAssertEqual(result.inflow.amount(in: "USD") - result.outflow.amount(in: "USD"), sum(rows))
    }

    func testCurrenciesNetSeparately() {
        let rows = [
            txn("-100", dining),                       // USD spend
            txn("30", dining, account: cadAccount),    // CAD payback
        ]
        let result = totals(rows)
        XCTAssertEqual(result.outflow.amount(in: "USD"), d("100"))
        XCTAssertEqual(result.inflow.amount(in: "CAD"), d("30"))
        XCTAssertEqual(result.outflow.amount(in: "CAD"), 0)
    }

    func testMatchedTransfersSkippedUnlessIncluded() {
        let pair = UUID()
        let rows = [txn("-500", nil, pair: pair), txn("500", nil, pair: pair)]
        let skipped = totals(rows)
        XCTAssertTrue(skipped.inflow.isEmpty)
        XCTAssertTrue(skipped.outflow.isEmpty)

        let included = totals(rows, includeTransfers: true)
        XCTAssertEqual(included.inflow.amount(in: "USD"), d("500"))
        XCTAssertEqual(included.outflow.amount(in: "USD"), d("500"))
    }
}

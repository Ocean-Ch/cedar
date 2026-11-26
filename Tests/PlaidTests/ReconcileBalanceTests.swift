import XCTest
@testable import Cedar

/// `reconcileAccountBalance` must land an account's live balance exactly on
/// the bank's — whatever mix of Plaid-imported and hand-entered rows its
/// ledger holds. Regression: summing only Plaid rows left manual history
/// (charges typed in from before Plaid's window) on top of the bank's
/// figure, so Reconcile could never close that drift.
@MainActor
final class ReconcileBalanceTests: XCTestCase {

    private var container: DependencyContainer!
    private var engine: PlaidSyncEngine!
    private var cardId: UUID!

    override func setUp() {
        super.setUp()
        let db = try! AppDatabase.makeInMemory()
        container = DependencyContainer(db: db)
        engine = container.plaidSyncEngine
        cardId = UUID()
        try! container.accountRepo.save(
            Account(id: cardId, createdAt: Date(), name: "Freedom Rise",
                    type: .credit, currency: "USD", openingBalance: d("-1383.04")))
    }

    override func tearDown() {
        container = nil; engine = nil; cardId = nil
        super.tearDown()
    }

    /// Decimal from a string — float literals carry binary noise.
    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func add(_ amount: Decimal, daysAgo: Int, source: String?, pending: Bool = false) throws {
        try container.transactionRepo.save(Transaction(
            id: UUID(), createdAt: Date(), accountId: cardId, amount: amount,
            date: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!,
            merchant: "Row", isPending: pending, importSource: source))
    }

    private func liveBalance() throws -> Decimal {
        try container.getAccountBalance.execute(.init(id: cardId))
    }

    func test_reconcile_countsHandEnteredRows() throws {
        // Hand-entered charges from before Plaid's window, then the Plaid
        // payment that paid them off. The bank says the card is at $0.
        try add(d("-1323.05"), daysAgo: 100, source: nil)
        try add(-60, daysAgo: 90, source: nil)
        try add(d("1383.04"), daysAgo: 95, source: "plaid")

        engine.reconcileAccountBalance(accountId: cardId, signedTarget: 0)

        XCTAssertEqual(try liveBalance(), 0)
        let account = try XCTUnwrap(container.accountRepo.fetch(id: cardId))
        XCTAssertEqual(account.openingBalance, d("0.01"))
    }

    func test_reconcile_ignoresPendingRows() throws {
        try add(-40, daysAgo: 10, source: "plaid")
        try add(-25, daysAgo: 0, source: "plaid", pending: true)

        engine.reconcileAccountBalance(accountId: cardId, signedTarget: -40)

        let account = try XCTUnwrap(container.accountRepo.fetch(id: cardId))
        XCTAssertEqual(account.openingBalance, 0)
    }

    func test_reconcile_returnsHowFarTheBalanceMoved() throws {
        try add(d("-1323.05"), daysAgo: 100, source: nil)
        try add(-60, daysAgo: 90, source: nil)
        try add(d("1383.04"), daysAgo: 95, source: "plaid")

        let moved = engine.reconcileAccountBalance(accountId: cardId, signedTarget: 0)
        XCTAssertEqual(moved, d("1383.05"))
        // Already matching: a second run moves nothing.
        XCTAssertEqual(engine.reconcileAccountBalance(accountId: cardId, signedTarget: 0), 0)
    }

    func test_reconcileNote_summaries() {
        typealias Note = BankSyncCoordinator.ReconcileNote
        let none = Note(at: Date(), adjusted: [], accountCount: 3)
        XCTAssertEqual(none.summary(institutionName: "Chase"),
                       "Reconciled — all 3 accounts already matched Chase")
        let one = Note(at: Date(),
                       adjusted: [(accountId: cardId, name: "Freedom", change: d("1383.05"), currency: "USD")],
                       accountCount: 3)
        XCTAssertEqual(one.summary(institutionName: "Chase"),
                       "Reconciled — moved Freedom by +US$1,383.05 to match Chase")
        XCTAssertEqual(Note.signed(d("-12.5"), "CAD"), "−CA$12.50")
    }

    func test_reconcile_plaidOnlyLedger_unchanged() throws {
        try add(-200, daysAgo: 5, source: "plaid")
        try add(50, daysAgo: 3, source: "plaid")

        engine.reconcileAccountBalance(accountId: cardId, signedTarget: -500)

        XCTAssertEqual(try liveBalance(), -500)
    }
}

import XCTest
@testable import Cedar

/// Coverage for `PlaidSyncEngine`'s transaction dedup / reconciliation across
/// syncs (plaid-gaps: re-issued ids doubled the ledger). Exercises `applyPage`
/// against a real in-memory DB so the fetch-by-plaidId + delete paths run for
/// real. Plaid's sandbox can't reproduce pending → posted on demand, hence the
/// hand-built pages.
@MainActor
final class PlaidSyncDedupTests: XCTestCase {

    private var container: DependencyContainer!
    private var engine: PlaidSyncEngine!
    private var accountId: UUID!
    private let plaidAccountId = "plaid-acct-1"

    override func setUp() {
        super.setUp()
        let db = try! AppDatabase.makeInMemory()
        container = DependencyContainer(db: db)
        engine = container.plaidSyncEngine
        accountId = UUID()
        try! container.accountRepo.save(
            Account(id: accountId, createdAt: Date(), name: "Checking",
                    type: .chequing, currency: "USD", openingBalance: 0))
        try! container.plaidAccountLinkRepo.save(
            PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: plaidAccountId,
                             plaidConnectionId: UUID(), cedarAccountId: accountId,
                             plaidAccountName: "Checking", plaidAccountType: "depository",
                             plaidAccountSubtype: "checking"))
    }

    override func tearDown() {
        container = nil; engine = nil; accountId = nil
        super.tearDown()
    }

    // MARK: - Builders

    private func plaidTxn(id: String, amount: Double, pending: Bool,
                          pendingId: String? = nil, name: String = "PAYROLL") -> PlaidTransaction {
        PlaidTransaction(
            transaction_id: id, account_id: plaidAccountId, amount: amount,
            iso_currency_code: "USD", date: "2026-06-30", authorized_date: "2026-06-30",
            name: name, merchant_name: nil, pending: pending,
            pending_transaction_id: pendingId, category: nil, personal_finance_category: nil)
    }

    private func page(added: [PlaidTransaction] = [], modified: [PlaidTransaction] = [],
                      removed: [String] = []) -> SyncTransactionsResponse {
        SyncTransactionsResponse(
            added: added, modified: modified,
            removed: removed.map { PlaidRemovedTransaction(transaction_id: $0, account_id: nil) },
            next_cursor: "cursor", has_more: false)
    }

    private func allTxns() -> [Transaction] {
        (try? container.transactionRepo.fetchAll(filter: TransactionFilter())) ?? []
    }

    // MARK: - Tests

    /// The regression that inflated net worth: a pending row that later posts
    /// under a NEW id must reconcile into a single row, not double.
    func test_pendingThenPosted_reconcilesInPlace_noDuplicate() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "pending-1", amount: 5398.69, pending: true)]), rules: [])
        XCTAssertEqual(allTxns().count, 1)

        let report = try engine.applyPage(
            page(added: [plaidTxn(id: "posted-1", amount: 5398.69, pending: false, pendingId: "pending-1")]),
            rules: [])

        let txns = allTxns()
        XCTAssertEqual(txns.count, 1, "posting must not create a duplicate")
        XCTAssertEqual(txns.first?.plaidTransactionId, "posted-1")
        XCTAssertEqual(txns.first?.isPending, false)
        XCTAssertEqual(report.modified, 1, "should reconcile, not add")
        XCTAssertEqual(report.added, 0)
    }

    /// Reconciliation must preserve fields the user owns (category, review state).
    func test_reconcile_preservesUserEdits() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "pending-1", amount: -100, pending: true)]), rules: [])
        var edited = try XCTUnwrap(allTxns().first)
        let cat = UUID()
        edited.categoryId = cat
        edited.needsReview = false
        try container.transactionRepo.save(edited)

        _ = try engine.applyPage(
            page(added: [plaidTxn(id: "posted-1", amount: -100, pending: false, pendingId: "pending-1")]),
            rules: [])

        let after = allTxns()
        XCTAssertEqual(after.count, 1)
        XCTAssertEqual(after.first?.categoryId, cat, "reconcile must keep the user's category")
        XCTAssertEqual(after.first?.needsReview, false, "reconcile must not re-flag a reviewed row")
    }

    /// A removed transaction must leave the ledger entirely — not linger with a
    /// note while still moving balances.
    func test_removed_deletesRow() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "t1", amount: -50, pending: false)]), rules: [])
        XCTAssertEqual(allTxns().count, 1)

        let report = try engine.applyPage(page(removed: ["t1"]), rules: [])
        XCTAssertTrue(allTxns().isEmpty, "removed transaction must not keep affecting balances")
        XCTAssertEqual(report.removed, 1)
    }

    /// No regression: an identical re-send (same id) is still skipped.
    func test_sameIdResend_isSkipped() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "t1", amount: -50, pending: false)]), rules: [])
        let report = try engine.applyPage(page(added: [plaidTxn(id: "t1", amount: -50, pending: false)]), rules: [])
        XCTAssertEqual(allTxns().count, 1)
        XCTAssertEqual(report.skipped, 1)
    }

    /// A posted row whose `pending_transaction_id` matches nothing (pending was
    /// never seen) is added normally — no data loss.
    func test_postedWithUnknownPendingId_addsNormally() throws {
        let report = try engine.applyPage(
            page(added: [plaidTxn(id: "posted-1", amount: -100, pending: false, pendingId: "never-seen")]),
            rules: [])
        XCTAssertEqual(allTxns().count, 1)
        XCTAssertEqual(report.added, 1)
    }
}

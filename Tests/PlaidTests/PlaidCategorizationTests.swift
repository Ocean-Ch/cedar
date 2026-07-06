import XCTest
@testable import Cedar

/// Layer 1 auto-categorization wired into `PlaidSyncEngine.applyPage`: a Plaid
/// transaction's `personal_finance_category` is mapped onto a Cedar system
/// category at ingest, guarded against the live category set. Runs against a
/// real in-memory DB (seeded with the system categories) so the fetch + save
/// paths execute for real.
@MainActor
final class PlaidCategorizationTests: XCTestCase {

    private var container: DependencyContainer!
    private var engine: PlaidSyncEngine!
    private var accountId: UUID!
    private let plaidAccountId = "plaid-acct-cat"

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

    private func systemId(_ name: String) -> UUID {
        SystemCategories.all.first { $0.name == name }!.id
    }

    private func plaidTxn(id: String, detailed: String?) -> PlaidTransaction {
        PlaidTransaction(
            transaction_id: id, account_id: plaidAccountId, amount: 42.00,
            iso_currency_code: "USD", date: "2026-06-30", authorized_date: "2026-06-30",
            name: "MERCHANT", merchant_name: nil, pending: false,
            pending_transaction_id: nil, category: nil,
            personal_finance_category: detailed.map {
                PlaidPersonalFinanceCategory(primary: nil, detailed: $0)
            })
    }

    private func page(_ added: [PlaidTransaction]) -> SyncTransactionsResponse {
        SyncTransactionsResponse(added: added, modified: [], removed: [],
                                 next_cursor: "cursor", has_more: false)
    }

    private func allTxns() -> [Transaction] {
        (try? container.transactionRepo.fetchAll(filter: TransactionFilter())) ?? []
    }

    // MARK: - Tests

    func test_added_groceriesTxn_getsGroceriesCategory() throws {
        _ = try engine.applyPage(
            page([plaidTxn(id: "t1", detailed: "FOOD_AND_DRINK_GROCERIES")]), rules: [])
        let txn = try XCTUnwrap(allTxns().first)
        XCTAssertEqual(txn.categoryId, systemId("Groceries"))
        // A suggestion is not a confirmation — the row still needs review.
        XCTAssertTrue(txn.needsReview)
    }

    func test_added_transferTxn_leftUncategorizedForReview() throws {
        _ = try engine.applyPage(
            page([plaidTxn(id: "t2", detailed: "TRANSFER_OUT_WITHDRAWAL")]), rules: [])
        let txn = try XCTUnwrap(allTxns().first)
        XCTAssertNil(txn.categoryId)
    }

    func test_added_noPlaidCategory_leftUncategorizedForReview() throws {
        _ = try engine.applyPage(
            page([plaidTxn(id: "t3", detailed: nil)]), rules: [])
        let txn = try XCTUnwrap(allTxns().first)
        XCTAssertNil(txn.categoryId)
    }

    /// The delete edge: if the user has deleted the default a Plaid category
    /// maps to, the existence guard must degrade to "no suggestion" rather than
    /// write a categoryId that points at a category that no longer exists.
    func test_added_mappedCategoryDeleted_guardLeavesUncategorized() throws {
        try container.deleteCategory.execute(
            .init(id: systemId("Dining Out"), reassignTo: nil))
        _ = try engine.applyPage(
            page([plaidTxn(id: "t4", detailed: "FOOD_AND_DRINK_FAST_FOOD")]), rules: [])
        let txn = try XCTUnwrap(allTxns().first { $0.plaidTransactionId == "t4" })
        XCTAssertNil(txn.categoryId)
    }
}

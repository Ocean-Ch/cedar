import XCTest
@testable import Cedar

/// Coverage for the re-import path: clearing a connection's cursor makes Plaid
/// replay its whole history, and that replay must be purely additive.
///
/// The guarantee under test is the one that makes the feature safe to run on a
/// ledger the user has already curated — a replayed transaction Cedar already
/// holds is skipped outright, so categories, tags, and notes survive, and the
/// ledger does not double. The transactions that DO come back are the ones an
/// earlier sync skipped for want of an account mapping, which are otherwise
/// stranded behind the cursor forever.
@MainActor
final class PlaidReimportTests: XCTestCase {

    private var container: DependencyContainer!
    private var engine: PlaidSyncEngine!
    private var accountId: UUID!
    private let mappedAccount = "plaid-acct-mapped"
    private let unmappedAccount = "plaid-acct-unmapped"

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
            PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: mappedAccount,
                             plaidConnectionId: UUID(), cedarAccountId: accountId,
                             plaidAccountName: "Checking", plaidAccountType: "depository",
                             plaidAccountSubtype: "checking"))
    }

    override func tearDown() {
        container = nil; engine = nil; accountId = nil
        super.tearDown()
    }

    // MARK: - Builders

    private func plaidTxn(id: String, account: String, name: String = "COFFEE") -> PlaidTransaction {
        PlaidTransaction(
            transaction_id: id, account_id: account, amount: 4.50,
            iso_currency_code: "USD", date: "2026-06-30", authorized_date: "2026-06-30",
            name: name, merchant_name: nil, pending: false,
            pending_transaction_id: nil, category: nil, personal_finance_category: nil)
    }

    private func page(_ added: [PlaidTransaction]) -> SyncTransactionsResponse {
        SyncTransactionsResponse(
            added: added, modified: [], removed: [],
            next_cursor: "cursor", has_more: false)
    }

    private func allTxns() -> [Transaction] {
        (try? container.transactionRepo.fetchAll(filter: TransactionFilter())) ?? []
    }

    // MARK: - Tests

    /// The regression this feature must not cause: replaying history over a
    /// ledger that already holds it changes nothing at all.
    func test_replayingSamePage_addsNothingAndPreservesUserEdits() throws {
        let first = try engine.applyPage(page([plaidTxn(id: "txn-1", account: mappedAccount)]), rules: [])
        XCTAssertEqual(first.added, 1)
        XCTAssertEqual(allTxns().count, 1)

        // The user categorises and annotates it, the way a curated ledger looks.
        var txn = try XCTUnwrap(allTxns().first)
        let categoryId = UUID()
        try container.categoryRepo.save(
            Category(id: categoryId, createdAt: Date(), name: "Coffee",
                     color: "#000000", icon: "cup", parentCategoryId: nil,
                     isSystem: false, kind: .expense))
        txn.categoryId = categoryId
        txn.note = "with Sam"
        try container.transactionRepo.save(txn)

        // Cursor reset → Plaid replays the same transaction as `added`.
        let replay = try engine.applyPage(page([plaidTxn(id: "txn-1", account: mappedAccount)]), rules: [])

        XCTAssertEqual(replay.added, 0, "a transaction already held must not be re-added")
        XCTAssertEqual(replay.skipped, 1)
        XCTAssertEqual(allTxns().count, 1, "the ledger must not double")

        let after = try XCTUnwrap(allTxns().first)
        XCTAssertEqual(after.categoryId, categoryId, "user categorisation must survive a replay")
        XCTAssertEqual(after.note, "with Sam", "user note must survive a replay")
    }

    /// The reason the feature exists: a transaction skipped for a missing
    /// account mapping is recoverable once that mapping is made, but ONLY by
    /// replaying — an ordinary sync has already moved the cursor past it.
    func test_transactionSkippedForMissingMapping_isImportedAfterMappingAndReplay() throws {
        let first = try engine.applyPage(page([plaidTxn(id: "txn-2", account: unmappedAccount)]), rules: [])
        XCTAssertEqual(first.skipped, 1, "no mapping yet, so nothing is imported")
        XCTAssertEqual(allTxns().count, 0)

        // The user maps the account (what the post-Link mapping sheet writes).
        try container.plaidAccountLinkRepo.save(
            PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: unmappedAccount,
                             plaidConnectionId: UUID(), cedarAccountId: accountId,
                             plaidAccountName: "Savings", plaidAccountType: "depository",
                             plaidAccountSubtype: "savings"))

        let replay = try engine.applyPage(page([plaidTxn(id: "txn-2", account: unmappedAccount)]), rules: [])
        XCTAssertEqual(replay.added, 1, "the once-stranded transaction is recovered")
        XCTAssertEqual(allTxns().count, 1)
    }

    /// Clearing the cursor is the whole mechanism — it must actually persist,
    /// or the next sync resumes from where it left off and replays nothing.
    func test_resetCursor_clearsStoredCursorAndKeepsConnectionOtherwiseIntact() throws {
        let connectionId = UUID()
        var connection = PlaidConnection(
            id: connectionId, createdAt: Date(), institutionId: "ins_1",
            institutionName: "Chase", keychainTag: "cedar.plaid.token.\(connectionId)",
            cursor: "cursor-far-along", lastSyncedAt: Date(), syncStatus: .idle,
            lastErrorMessage: nil)
        try container.plaidConnectionRepo.save(connection)

        connection = try ResetPlaidConnectionCursorUseCase(
            connections: container.plaidConnectionRepo
        ).execute(.init(id: connectionId))

        XCTAssertNil(connection.cursor)
        let stored = try XCTUnwrap(container.plaidConnectionRepo.fetch(id: connectionId))
        XCTAssertNil(stored.cursor, "the cleared cursor must be persisted, not just returned")
        XCTAssertEqual(stored.keychainTag, "cedar.plaid.token.\(connectionId)",
                       "resetting the cursor must not disturb the access token binding")
        XCTAssertEqual(stored.institutionName, "Chase")
    }
}

import XCTest
@testable import Cedar

/// What the Plaid sync does now that two devices can share a ledger:
/// transactions for unmapped accounts wait instead of being lost past the
/// cursor, rows the user deleted stay deleted, and imported ids are the same
/// on every device.
@MainActor
final class PlaidParkingAndTombstoneTests: XCTestCase {

    private var container: DependencyContainer!
    private var engine: PlaidSyncEngine!
    private var accountId: UUID!
    private let mapped = "plaid-acct-mapped"
    private let unmapped = "plaid-acct-unmapped"

    override func setUp() {
        super.setUp()
        container = DependencyContainer(db: try! AppDatabase.makeInMemory())
        engine = container.plaidSyncEngine
        accountId = UUID()
        try! container.accountRepo.save(
            Account(id: accountId, createdAt: Date(), name: "Checking",
                    type: .chequing, currency: "USD", openingBalance: 0))
        try! container.plaidAccountLinkRepo.save(link(mapped, to: accountId))
    }

    override func tearDown() {
        container = nil; engine = nil; accountId = nil
        super.tearDown()
    }

    // MARK: - Builders

    private func link(_ plaidAccountId: String, to cedarAccountId: UUID) -> PlaidAccountLink {
        PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: plaidAccountId,
                         plaidConnectionId: UUID(), cedarAccountId: cedarAccountId,
                         plaidAccountName: "Account", plaidAccountType: "depository",
                         plaidAccountSubtype: "checking")
    }

    private func plaidTxn(id: String, account: String? = nil, pending: Bool = false,
                          pendingId: String? = nil) -> PlaidTransaction {
        PlaidTransaction(
            transaction_id: id, account_id: account ?? mapped, amount: 12.5,
            iso_currency_code: "USD", date: "2026-06-30", authorized_date: "2026-06-30",
            name: "COFFEE", merchant_name: nil, pending: pending,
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

    // MARK: - Identity

    func test_importedId_isDerivedFromPlaidsFirstId() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "posted-1", pendingId: "pending-1")]), rules: [])
        XCTAssertEqual(allTxns().first?.id,
                       StableID.plaidTransaction(transactionId: "posted-1", pendingTransactionId: "pending-1"))
    }

    // MARK: - Parking

    func test_unmappedAccount_isParked_thenImportedOnceMapped() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "t-1", account: unmapped)]), rules: [])
        XCTAssertTrue(allTxns().isEmpty)
        XCTAssertEqual(try container.parkedPlaidTransactionRepo.fetchAll().map(\.plaidTransactionId), ["t-1"])

        // Replaying with the account still unmapped keeps it waiting.
        try engine.replayParked(rules: [])
        XCTAssertEqual(try container.parkedPlaidTransactionRepo.fetchAll().count, 1)

        let second = UUID()
        try container.accountRepo.save(
            Account(id: second, createdAt: Date(), name: "Savings",
                    type: .savings, currency: "USD", openingBalance: 0))
        try container.plaidAccountLinkRepo.save(link(unmapped, to: second))
        try engine.replayParked(rules: [])

        XCTAssertEqual(allTxns().map(\.accountId), [second])
        XCTAssertTrue(try container.parkedPlaidTransactionRepo.fetchAll().isEmpty)
    }

    func test_removedWhileParked_isDropped() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "t-1", account: unmapped)]), rules: [])
        _ = try engine.applyPage(page(removed: ["t-1"]), rules: [])
        XCTAssertTrue(try container.parkedPlaidTransactionRepo.fetchAll().isEmpty)
    }

    // MARK: - Tombstones

    /// The user deleted an imported row (here, or on the other device). A
    /// Plaid feed that is behind re-sends it; it must not come back.
    func test_userDeletedRow_isNotReimported() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "t-1")]), rules: [])
        let row = try XCTUnwrap(allTxns().first)
        try container.transactionRepo.delete(id: row.id)
        XCTAssertTrue(try container.transactionRepo.wasDeleted(id: row.id))

        _ = try engine.applyPage(page(added: [plaidTxn(id: "t-1")]), rules: [])
        XCTAssertTrue(allTxns().isEmpty)
        _ = try engine.applyPage(page(modified: [plaidTxn(id: "t-1")]), rules: [])
        XCTAssertTrue(allTxns().isEmpty)
    }

    /// The bank withdrawing a row is not the user's choice: no tombstone, so
    /// a later re-issue can import again.
    func test_bankRemoval_leavesNoTombstone() throws {
        _ = try engine.applyPage(page(added: [plaidTxn(id: "t-1")]), rules: [])
        let row = try XCTUnwrap(allTxns().first)

        _ = try engine.applyPage(page(removed: ["t-1"]), rules: [])

        XCTAssertTrue(allTxns().isEmpty)
        XCTAssertFalse(try container.transactionRepo.wasDeleted(id: row.id))
    }

    func test_manualRowDeletion_leavesNoTombstone() throws {
        let manual = Transaction(id: UUID(), createdAt: Date(), accountId: accountId,
                                 amount: -3, date: Date(), merchant: "Cash")
        try container.transactionRepo.save(manual)
        try container.transactionRepo.delete(id: manual.id)
        XCTAssertFalse(try container.transactionRepo.wasDeleted(id: manual.id))
    }
}

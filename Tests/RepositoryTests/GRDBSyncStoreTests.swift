import XCTest
import GRDB
@testable import Cedar

/// The storage half of ledger sync, against a real in-memory database: the
/// outbox triggers, turning rows into records and back, last-writer-wins, and
/// the collisions two devices can produce.
final class GRDBSyncStoreTests: XCTestCase {

    private var db: AppDatabase!
    private var store: GRDBSyncStore!
    private var accounts: GRDBAccountRepository!
    private var transactions: GRDBTransactionRepository!

    override func setUp() {
        super.setUp()
        db = try! AppDatabase.makeInMemory()
        store = GRDBSyncStore(db: db)
        accounts = GRDBAccountRepository(db: db)
        transactions = GRDBTransactionRepository(db: db)
        // System categories are seeded by migration 001 before the triggers
        // exist; start every test from an empty outbox.
        try! db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }
    }

    override func tearDown() {
        db = nil; store = nil; accounts = nil; transactions = nil
        super.tearDown()
    }

    // MARK: - Builders

    private func makeAccount(name: String = "Checking") throws -> Account {
        let account = Account(id: UUID(), createdAt: Date(), name: name, type: .chequing,
                              currency: "USD", openingBalance: 100)
        try accounts.save(account)
        return account
    }

    private func makeTransaction(accountId: UUID, plaidId: String? = nil, merchant: String = "Coffee") throws -> Transaction {
        let txn = Transaction(id: UUID(), createdAt: Date(), accountId: accountId, amount: -4.5,
                              date: Date(), merchant: merchant,
                              plaidTransactionId: plaidId, importSource: plaidId == nil ? nil : "plaid")
        try transactions.save(txn)
        return txn
    }

    private func names() throws -> Set<String> {
        Set(try store.outboxEntries().map(\.recordName))
    }

    // MARK: - Outbox

    func test_hasLedgerData_ignoresSeededCategories() throws {
        XCTAssertFalse(try store.hasLedgerData(), "a fresh database only has seeded categories")
        _ = try makeAccount()
        XCTAssertTrue(try store.hasLedgerData())
    }

    func test_insertUpdateDelete_allQueueTheRow() throws {
        let account = try makeAccount()
        let name = SyncRecord.name(table: "account", key: account.id.uuidString)
        XCTAssertEqual(try names(), [name])

        try db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }
        var renamed = account
        renamed.name = "Everyday"
        try accounts.save(renamed)
        XCTAssertEqual(try names(), [name])

        try db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }
        try accounts.delete(id: account.id)
        XCTAssertEqual(try names(), [name])
        XCTAssertNil(try store.record(named: name), "a deleted row has no record: send a deletion")
    }

    func test_noOpSave_doesNotQueue() throws {
        let account = try makeAccount()
        try db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }
        try accounts.save(account)
        XCTAssertTrue(try names().isEmpty, "saving an unchanged row must not resend it")
    }

    func test_localOnlyColumns_doNotQueue() throws {
        let link = PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: "pa-1",
                                    plaidConnectionId: UUID(), cedarAccountId: UUID(),
                                    plaidAccountName: "Checking", plaidAccountType: "depository",
                                    plaidAccountSubtype: "checking")
        let links = GRDBPlaidAccountLinkRepository(db: db)
        try links.save(link)
        try db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }
        try db.queue.write {
            try $0.execute(sql: "UPDATE plaid_account_link SET lastKnownBalance = '12.34' WHERE id = ?",
                           arguments: [link.id.uuidString])
        }
        XCTAssertTrue(try names().isEmpty, "a device's own balance stamp is not ledger data")
    }

    func test_taggingATransaction_queuesTheTransaction() throws {
        let account = try makeAccount()
        let txn = try makeTransaction(accountId: account.id)
        let tag = Tag(id: UUID(), createdAt: Date(), name: "Trip")
        let tags = GRDBTagRepository(db: db)
        try tags.save(tag)
        try db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }

        try tags.setTags([tag.id], for: txn.id)

        let name = SyncRecord.name(table: "transaction", key: txn.id.uuidString)
        XCTAssertEqual(try names(), [name])
        XCTAssertEqual(try store.record(named: name)?.fields[SyncRecord.tagsField], .text(tag.id.uuidString))
    }

    // MARK: - Round trip

    /// One device's rows, sent and applied on a second device, come out
    /// byte-for-byte the same — and applying them doesn't queue them again.
    func test_recordsApplyOnAnotherDevice_identically_withoutEcho() throws {
        let account = try makeAccount()
        let txn = try makeTransaction(accountId: account.id, plaidId: "plaid-1")
        let sent = try store.outboxEntries().compactMap { try store.record(named: $0.recordName) }
        XCTAssertEqual(sent.count, 2)

        let other = try AppDatabase.makeInMemory()
        let otherStore = GRDBSyncStore(db: other)
        try other.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }
        let outcome = try otherStore.apply(sent, deletions: [])

        XCTAssertEqual(outcome.applied, 2)
        XCTAssertTrue(try otherStore.outboxEntries().isEmpty, "received rows must not echo back out")
        let copy = try GRDBTransactionRepository(db: other).fetch(id: txn.id)
        XCTAssertEqual(copy?.amount, txn.amount)
        XCTAssertEqual(copy?.merchant, txn.merchant)
        XCTAssertEqual(copy?.plaidTransactionId, "plaid-1")
        XCTAssertEqual(try GRDBAccountRepository(db: other).fetch(id: account.id)?.openingBalance, 100)
    }

    func test_deletionFromAnotherDevice_removesRow_andTombstonesPlaidRows() throws {
        let account = try makeAccount()
        let txn = try makeTransaction(accountId: account.id, plaidId: "plaid-1")
        let name = SyncRecord.name(table: "transaction", key: txn.id.uuidString)
        try db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }

        let outcome = try store.apply([], deletions: [SyncDeletion(recordName: name, modifiedAt: Date())])

        XCTAssertEqual(outcome.deleted, 1)
        XCTAssertNil(try transactions.fetch(id: txn.id))
        XCTAssertTrue(try transactions.wasDeleted(id: txn.id),
                      "a lagging Plaid feed on this device must not bring it back")
        XCTAssertTrue(try store.outboxEntries().isEmpty)
    }

    // MARK: - Last writer wins

    func test_olderDeletion_losesToNewerLocalEdit() throws {
        let account = try makeAccount(name: "Kept")
        let name = SyncRecord.name(table: "account", key: account.id.uuidString)

        let outcome = try store.apply([], deletions: [
            SyncDeletion(recordName: name, modifiedAt: Date(timeIntervalSinceNow: -3600)),
        ])

        XCTAssertEqual(outcome.keptLocal, 1)
        XCTAssertEqual(try accounts.fetch(id: account.id)?.name, "Kept")
        XCTAssertEqual(try names(), [name], "the edit goes up and replaces the deletion")
    }

    func test_newerLocalChange_survivesOlderIncoming() throws {
        let account = try makeAccount(name: "Local name")
        let name = SyncRecord.name(table: "account", key: account.id.uuidString)
        var incoming = try XCTUnwrap(store.record(named: name))
        incoming.fields["name"] = .text("Older remote name")
        incoming.modifiedAt = Date(timeIntervalSinceNow: -3600)

        let outcome = try store.apply([incoming], deletions: [])

        XCTAssertEqual(outcome.keptLocal, 1)
        XCTAssertEqual(try accounts.fetch(id: account.id)?.name, "Local name")
        XCTAssertEqual(try names(), [name], "ours still goes up")
    }

    func test_newerIncoming_replacesLocal_andClearsOutbox() throws {
        let account = try makeAccount(name: "Local name")
        let name = SyncRecord.name(table: "account", key: account.id.uuidString)
        var incoming = try XCTUnwrap(store.record(named: name))
        incoming.fields["name"] = .text("Newer remote name")
        incoming.modifiedAt = Date(timeIntervalSinceNow: 3600)

        let outcome = try store.apply([incoming], deletions: [])

        XCTAssertEqual(outcome.applied, 1)
        XCTAssertEqual(try accounts.fetch(id: account.id)?.name, "Newer remote name")
        XCTAssertTrue(try names().isEmpty)
    }

    // MARK: - Collisions and ordering

    /// Two devices imported the same bank row under different ids. Both keep
    /// the smaller id; the larger is deleted everywhere.
    func test_samePlaidRowUnderTwoIds_smallerIdWins() throws {
        let account = try makeAccount()
        let local = try makeTransaction(accountId: account.id, plaidId: "plaid-dup")
        let localName = SyncRecord.name(table: "transaction", key: local.id.uuidString)
        var incoming = try XCTUnwrap(store.record(named: localName))
        let smaller = "00000000-0000-0000-0000-000000000001"
        incoming.recordName = SyncRecord.name(table: "transaction", key: smaller)
        incoming.fields["id"] = .text(smaller)
        try db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }

        _ = try store.apply([incoming], deletions: [])

        let rows = try transactions.fetchAll(filter: TransactionFilter())
        XCTAssertEqual(rows.map(\.id.uuidString), [smaller])
        XCTAssertEqual(try names(), [localName], "the loser's record is deleted from iCloud")
        XCTAssertNil(try store.record(named: localName))
    }

    func test_snapshotBeforeItsAccount_isHeldThenApplied() throws {
        let account = try makeAccount(name: "Brokerage")
        let snapshots = GRDBAccountValueSnapshotRepository(db: db)
        let day = Calendar.current.startOfDay(for: Date())
        try snapshots.save(AccountValueSnapshot(accountId: account.id, date: day, value: 1234, recordedAt: Date()))
        let records = try store.outboxEntries().compactMap { try store.record(named: $0.recordName) }
        let snapshot = try XCTUnwrap(records.first { $0.table == "account_value_snapshot" })
        let accountRecord = try XCTUnwrap(records.first { $0.table == "account" })

        let other = try AppDatabase.makeInMemory()
        let otherStore = GRDBSyncStore(db: other)
        let first = try otherStore.apply([snapshot], deletions: [])
        XCTAssertEqual(first.deferred, 1)

        let second = try otherStore.apply([accountRecord], deletions: [])
        XCTAssertEqual(second.applied, 2, "the held snapshot follows its account in")
        XCTAssertEqual(try GRDBAccountValueSnapshotRepository(db: other).fetchAll().filter { $0.accountId == account.id }.count, 1)
    }

    func test_newerSchema_isHeldAndFlagged() throws {
        let account = try makeAccount()
        var record = try XCTUnwrap(store.record(named: SyncRecord.name(table: "account", key: account.id.uuidString)))
        record.schema = "999_FromTheFuture"

        let outcome = try GRDBSyncStore(db: try AppDatabase.makeInMemory()).apply([record], deletions: [])

        XCTAssertEqual(outcome.deferred, 1)
        XCTAssertTrue(outcome.needsNewerApp)
    }

    // MARK: - Connections

    /// A device that already syncs a bank keeps its own place in Plaid's
    /// feed; one that is new to the connection takes the sender's.
    func test_connectionCursor_onlyTravelsToADeviceWithoutOne() throws {
        let connections = GRDBPlaidConnectionRepository(db: db)
        var connection = PlaidConnection(id: UUID(), createdAt: Date(), institutionId: "ins_1",
                                         institutionName: "Bank", keychainTag: "tag-1",
                                         cursor: "sender-cursor", lastSyncedAt: nil,
                                         syncStatus: .idle, lastErrorMessage: nil)
        try connections.save(connection)
        let record = try XCTUnwrap(store.record(named: SyncRecord.name(table: "plaid_connection", key: connection.id.uuidString)))
        XCTAssertNil(record.fields["syncStatus"], "status is this device's own")

        let fresh = try AppDatabase.makeInMemory()
        _ = try GRDBSyncStore(db: fresh).apply([record], deletions: [])
        XCTAssertEqual(try GRDBPlaidConnectionRepository(db: fresh).fetch(id: connection.id)?.cursor, "sender-cursor")

        let syncing = try AppDatabase.makeInMemory()
        connection.cursor = "own-cursor"
        try GRDBPlaidConnectionRepository(db: syncing).save(connection)
        _ = try GRDBSyncStore(db: syncing).apply([record], deletions: [])
        XCTAssertEqual(try GRDBPlaidConnectionRepository(db: syncing).fetch(id: connection.id)?.cursor, "own-cursor")
    }

    // MARK: - Turning sync on

    func test_resetForAdoption_emptiesLedger_withoutQueueing() throws {
        let account = try makeAccount()
        _ = try makeTransaction(accountId: account.id, plaidId: "plaid-1")

        try store.resetForAdoption()

        XCTAssertTrue(try accounts.fetchAll().isEmpty)
        XCTAssertTrue(try transactions.fetchAll(filter: TransactionFilter()).isEmpty)
        XCTAssertTrue(try store.outboxEntries().isEmpty, "emptying to adopt must not delete iCloud's copy")
        XCTAssertFalse(try transactions.wasDeleted(id: UUID()))
    }

    func test_enqueueAll_queuesEveryRow() throws {
        let account = try makeAccount()
        _ = try makeTransaction(accountId: account.id)
        try db.queue.write { try $0.execute(sql: "DELETE FROM sync_outbox") }

        try store.enqueueAll()

        let categoryCount = try GRDBCategoryRepository(db: db).fetchAll().count
        XCTAssertEqual(try store.outboxEntries().count, categoryCount + 2)
    }

    func test_markSent_keepsEntryChangedSince() throws {
        let account = try makeAccount()
        let name = SyncRecord.name(table: "account", key: account.id.uuidString)
        let sentVersion = try XCTUnwrap(store.record(named: name))

        try store.markSent(recordName: name, modifiedAt: sentVersion.modifiedAt.addingTimeInterval(-1))
        XCTAssertEqual(try names(), [name], "changed after the version iCloud confirmed")

        try store.markSent(recordName: name, modifiedAt: sentVersion.modifiedAt)
        XCTAssertTrue(try names().isEmpty)

        // The server's echo of the version just sent changes nothing.
        let echo = try store.apply([sentVersion], deletions: [])
        XCTAssertEqual(echo, SyncApplyOutcome())
    }
}

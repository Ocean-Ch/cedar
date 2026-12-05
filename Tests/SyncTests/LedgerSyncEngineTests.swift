import XCTest
@testable import Cedar

/// Two devices, one server: the real engine, store and database on each side,
/// with `InMemorySyncServer` standing in for the Cloudflare Worker.
final class LedgerSyncEngineTests: XCTestCase {

    private let ledger = "Ledger-test"
    private let secret = SyncKeys.newSecret()
    private var server: InMemorySyncServer!
    private var devices: [Device] = []

    override func setUp() {
        super.setUp()
        server = InMemorySyncServer()
    }

    override func tearDown() async throws {
        for device in devices { await device.engine.stop() }
        devices = []
        server = nil
        try await super.tearDown()
    }

    // MARK: - A device

    private final class StatusBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value = LedgerSyncEngine.Status()
        var status: LedgerSyncEngine.Status {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private struct Device {
        let db: AppDatabase
        let store: GRDBSyncStore
        let engine: LedgerSyncEngine
        let statusBox: StatusBox
        var accounts: GRDBAccountRepository { GRDBAccountRepository(db: db) }
        var transactions: GRDBTransactionRepository { GRDBTransactionRepository(db: db) }
        var tags: GRDBTagRepository { GRDBTagRepository(db: db) }
        var status: LedgerSyncEngine.Status { statusBox.status }

        func sync() async { await engine.syncNow() }
    }

    private func makeDevice() throws -> Device {
        let db = try AppDatabase.makeInMemory()
        let store = GRDBSyncStore(db: db)
        let keys = SyncKeys(secret: secret, ledger: ledger)
        let box = StatusBox()
        let engine = LedgerSyncEngine(
            store: store,
            transport: server.transport(authToken: keys.authToken),
            keys: keys,
            ledger: ledger,
            interval: .seconds(3600),
            onApplied: { _ in },
            onStatus: { box.status = $0 })
        let device = Device(db: db, store: store, engine: engine, statusBox: box)
        devices.append(device)
        return device
    }

    /// What "Start with This Device" does (see `CloudSyncCoordinator`).
    private func startWithThisDevice(_ device: Device) async throws {
        let transport = server.transport(authToken: SyncKeys(secret: secret, ledger: ledger).authToken)
        try await transport.claim()
        let epoch = try await transport.reset(ledger: ledger)
        try device.store.forgetSyncState()
        try device.store.enqueueAll()
        try device.store.saveState(Data(epoch.utf8), key: LedgerSyncEngine.epochKey)
        await device.engine.start()
        await device.sync()
    }

    /// What "Use the Synced Ledger" does.
    private func useSyncedLedger(_ device: Device) async throws {
        let transport = server.transport(authToken: SyncKeys(secret: secret, ledger: ledger).authToken)
        let current = try await transport.epoch(ledger: ledger)
        let epoch = try XCTUnwrap(current)
        try device.store.resetForAdoption()
        try device.store.saveState(Data(epoch.utf8), key: LedgerSyncEngine.epochKey)
        await device.engine.start()
        await device.sync()
    }

    @discardableResult
    private func addAccount(_ device: Device, name: String) throws -> Account {
        let account = Account(id: UUID(), createdAt: Date(), name: name, type: .chequing,
                              currency: "USD", openingBalance: 250)
        try device.accounts.save(account)
        return account
    }

    @discardableResult
    private func addTransaction(_ device: Device, accountId: UUID, merchant: String) throws -> Transaction {
        let txn = Transaction(id: UUID(), createdAt: Date(), accountId: accountId, amount: -12.5,
                              date: Date(), merchant: merchant)
        try device.transactions.save(txn)
        return txn
    }

    private func everything(_ device: Device) throws -> [String] {
        let accounts = try device.accounts.fetchAll().map { "account \($0.id) \($0.name) \($0.openingBalance)" }
        let txns = try device.transactions.fetchAll(filter: TransactionFilter())
            .map { "txn \($0.id) \($0.merchant) \($0.amount)" }
        let tags = try device.tags.fetchAll().map { "tag \($0.id) \($0.name)" }
        return (accounts + txns + tags).sorted()
    }

    // MARK: - Tests

    func test_secondDevice_takesTheFirstDevicesLedgerExactly() async throws {
        let mac = try makeDevice()
        let checking = try addAccount(mac, name: "Checking")
        let coffee = try addTransaction(mac, accountId: checking.id, merchant: "Coffee")
        let trip = Tag(id: UUID(), createdAt: Date(), name: "Trip")
        try mac.tags.save(trip)
        try mac.tags.setTags([trip.id], for: coffee.id)

        let phone = try makeDevice()
        try addAccount(phone, name: "Stale phone account")

        try await startWithThisDevice(mac)
        XCTAssertTrue(try mac.store.outboxEntries().isEmpty, "everything went up")
        try await useSyncedLedger(phone)

        XCTAssertEqual(try everything(phone), try everything(mac))
        XCTAssertEqual(try phone.tags.fetchTags(for: coffee.id).map(\.id), [trip.id])
        XCTAssertNil(phone.status.lastError)
    }

    func test_editsAndDeletes_travelBothWays() async throws {
        let mac = try makeDevice()
        let account = try addAccount(mac, name: "Checking")
        let doomed = try addTransaction(mac, accountId: account.id, merchant: "Mistake")
        let phone = try makeDevice()
        try await startWithThisDevice(mac)
        try await useSyncedLedger(phone)

        var renamed = try XCTUnwrap(phone.accounts.fetch(id: account.id))
        renamed.name = "Everyday"
        try phone.accounts.save(renamed)
        await phone.sync()
        await mac.sync()
        XCTAssertEqual(try mac.accounts.fetch(id: account.id)?.name, "Everyday")

        try mac.transactions.delete(id: doomed.id)
        await mac.sync()
        await phone.sync()
        XCTAssertNil(try phone.transactions.fetch(id: doomed.id))
        XCTAssertEqual(try everything(phone), try everything(mac))
    }

    func test_sameRowEditedOnBoth_lastWriterWinsEverywhere() async throws {
        let mac = try makeDevice()
        let account = try addAccount(mac, name: "Checking")
        let phone = try makeDevice()
        try await startWithThisDevice(mac)
        try await useSyncedLedger(phone)

        var onMac = try XCTUnwrap(mac.accounts.fetch(id: account.id))
        onMac.name = "Mac's name"
        try mac.accounts.save(onMac)
        try await Task.sleep(for: .milliseconds(20))
        var onPhone = try XCTUnwrap(phone.accounts.fetch(id: account.id))
        onPhone.name = "Phone's later name"
        try phone.accounts.save(onPhone)

        // The earlier edit reaches the server last; it still loses.
        await phone.sync()
        await mac.sync()
        await phone.sync()

        XCTAssertEqual(try mac.accounts.fetch(id: account.id)?.name, "Phone's later name")
        XCTAssertEqual(try phone.accounts.fetch(id: account.id)?.name, "Phone's later name")
        XCTAssertTrue(try mac.store.outboxEntries().isEmpty)
    }

    func test_serverOnlyEverHoldsCiphertext() async throws {
        let mac = try makeDevice()
        let account = try addAccount(mac, name: "Secret Savings")
        try addTransaction(mac, accountId: account.id, merchant: "Hudson Coffee Roasters")
        try await startWithThisDevice(mac)

        let blobs = server.allBlobs
        XCTAssertFalse(blobs.isEmpty)
        for blob in blobs {
            let bytes = Data(base64Encoded: blob) ?? Data()
            let text = String(decoding: bytes, as: UTF8.self)
            XCTAssertFalse(text.contains("Hudson") || text.contains("Secret") || text.contains(account.id.uuidString))
        }
    }

    func test_ledgerReplacedElsewhere_isReported() async throws {
        let mac = try makeDevice()
        try addAccount(mac, name: "Checking")
        let phone = try makeDevice()
        try await startWithThisDevice(mac)
        try await useSyncedLedger(phone)

        // The phone starts over with its own ledger.
        try await startWithThisDevice(phone)
        await mac.sync()

        XCTAssertTrue(mac.status.replacedElsewhere)
        XCTAssertNotNil(mac.status.lastError)
    }

    func test_anotherKey_getsItsOwnSpace_andSeesNothing() async throws {
        let mac = try makeDevice()
        try addAccount(mac, name: "Checking")
        try await startWithThisDevice(mac)

        // Someone else's Cedar on the same server, with its own key.
        let stranger = server.transport(authToken: SyncKeys(secret: SyncKeys.newSecret(), ledger: ledger).authToken)
        try await stranger.claim()
        let strangersView = try await stranger.epoch(ledger: ledger)
        XCTAssertNil(strangersView, "another key must not see this ledger")

        // Starting its own ledger of the same name leaves this one alone.
        let epoch = try await stranger.reset(ledger: ledger)
        let page = try await stranger.pull(ledger: ledger, epoch: epoch, since: 0, limit: 500)
        XCTAssertTrue(page.records.isEmpty)

        try addAccount(mac, name: "Savings")
        await mac.sync()
        XCTAssertFalse(mac.status.replacedElsewhere)
        XCTAssertNil(mac.status.lastError)
    }
}

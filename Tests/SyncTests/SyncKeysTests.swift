import XCTest
@testable import Cedar

final class SyncKeysTests: XCTestCase {

    private let secret = SyncKeys.newSecret()

    func test_sealThenOpen_roundTrips() throws {
        let keys = SyncKeys(secret: secret, ledger: "Ledger-production")
        let record = SyncRecord(recordName: "tag/1", fields: ["name": .text("Trip")],
                                modifiedAt: Date(timeIntervalSince1970: 1_000), schema: "013_CloudSync")
        let id = keys.recordID("tag/1")
        let blob = try keys.seal(SyncEnvelope(recordName: "tag/1", record: record), id: id)

        XCTAssertEqual(try keys.open(blob, id: id), SyncEnvelope(recordName: "tag/1", record: record))
        XCTAssertFalse(blob.contains("Trip"))
    }

    /// The server can't move a record's contents under another record's id.
    func test_blobUnderAnotherId_doesNotOpen() throws {
        let keys = SyncKeys(secret: secret, ledger: "Ledger-production")
        let blob = try keys.seal(SyncEnvelope(recordName: "tag/1", record: nil), id: keys.recordID("tag/1"))
        XCTAssertThrowsError(try keys.open(blob, id: keys.recordID("tag/2")))
    }

    func test_ledgersAndSecrets_getDifferentKeys() throws {
        let production = SyncKeys(secret: secret, ledger: "Ledger-production")
        let mock = SyncKeys(secret: secret, ledger: "Ledger-mock")
        XCTAssertNotEqual(production.recordID("tag/1"), mock.recordID("tag/1"))
        XCTAssertEqual(production.authToken, mock.authToken, "one server login per secret")

        let blob = try production.seal(SyncEnvelope(recordName: "tag/1", record: nil), id: "x")
        XCTAssertThrowsError(try mock.open(blob, id: "x"))
        XCTAssertNotEqual(SyncKeys(secret: SyncKeys.newSecret(), ledger: "Ledger-production").authToken,
                          production.authToken)
    }

    func test_serverAddress_needsHTTPSExceptOnThisMachine() {
        XCTAssertNotNil(CloudSyncCoordinator.parseServer("https://cedar-sync.me.workers.dev"))
        XCTAssertNotNil(CloudSyncCoordinator.parseServer("  http://127.0.0.1:8787 "))
        XCTAssertNil(CloudSyncCoordinator.parseServer("http://cedar-sync.me.workers.dev"))
        XCTAssertNil(CloudSyncCoordinator.parseServer("cedar-sync"))
    }
}

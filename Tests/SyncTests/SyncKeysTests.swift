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

    func test_syncOffer_onlyWhereATapIsSafe() {
        typealias C = CloudSyncCoordinator
        func offer(ledger: Bool, key: Bool, synced: Bool = false, other: Bool = false) -> C.Offer? {
            C.offer(hasLedger: ledger, hasKey: key, syncedLedgerExists: synced, otherDeviceLikely: other)
        }
        XCTAssertEqual(offer(ledger: true, key: false), .turnOn)
        XCTAssertEqual(offer(ledger: false, key: true, synced: true), .useSyncedLedger)
        // An empty device whose key hasn't arrived is never offered a turn-on:
        // starting a ledger there would replace the key the other device uses.
        XCTAssertNil(offer(ledger: false, key: false))
        XCTAssertNil(offer(ledger: false, key: true))
        // ...but when Cedar looks set up elsewhere, it points there.
        XCTAssertEqual(offer(ledger: false, key: false, other: true), .setUpElsewhere)
        // The hint is only for empty devices without a key.
        XCTAssertEqual(offer(ledger: true, key: false, other: true), .turnOn)
        XCTAssertEqual(offer(ledger: false, key: true, synced: true, other: true), .useSyncedLedger)
        // A device with its own ledger and a key: offer the synced one (the
        // card confirms, since it replaces this device's).
        XCTAssertEqual(offer(ledger: true, key: true, synced: true), .replaceWithSyncedLedger)
        XCTAssertEqual(offer(ledger: true, key: true, synced: true, other: true), .replaceWithSyncedLedger)
        XCTAssertNil(offer(ledger: true, key: true, synced: false))
    }
}

import XCTest
@testable import Cedar

final class StableIDTests: XCTestCase {

    func test_uuid_sameName_sameId() {
        XCTAssertEqual(StableID.uuid("abc"), StableID.uuid("abc"))
        XCTAssertNotEqual(StableID.uuid("abc"), StableID.uuid("abd"))
    }

    func test_uuid_isVersion5() {
        let id = StableID.uuid("anything").uuid
        XCTAssertEqual(id.6 >> 4, 5)
        XCTAssertEqual(id.8 >> 6, 0b10)
    }

    /// A device that saw the pending row and one that only saw the posted
    /// row must land on the same id.
    func test_plaidTransaction_pendingAndPosted_agree() {
        let fromPending = StableID.plaidTransaction(transactionId: "P", pendingTransactionId: nil)
        let fromPosted = StableID.plaidTransaction(transactionId: "T", pendingTransactionId: "P")
        XCTAssertEqual(fromPending, fromPosted)
    }

    func test_transferPair_orderDoesNotMatter() {
        let a = UUID(), b = UUID()
        XCTAssertEqual(StableID.transferPair(a, b), StableID.transferPair(b, a))
    }
}

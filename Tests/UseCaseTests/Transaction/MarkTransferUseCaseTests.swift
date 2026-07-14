import XCTest
@testable import Cedar

/// Coverage for manually pairing (and unpairing) two existing transactions as a
/// transfer — the flow for Wise-style cross-currency moves the auto-matcher
/// can't detect.
final class MarkTransferUseCaseTests: XCTestCase {

    private var repo: MockTransactionRepository!
    private var mark: MarkTransferUseCase!
    private var unmark: UnmarkTransferUseCase!

    override func setUp() {
        super.setUp()
        repo = MockTransactionRepository()
        mark = MarkTransferUseCase(transactions: repo)
        unmark = UnmarkTransferUseCase(transactions: repo)
    }

    override func tearDown() {
        repo = nil; mark = nil; unmark = nil
        super.tearDown()
    }

    private func txn(_ amount: String, account: UUID) -> Transaction {
        Transaction(id: UUID(), createdAt: Date(), accountId: account,
                    amount: Decimal(string: amount)!, date: Date(), merchant: "t",
                    importSource: "plaid")
    }

    /// Cross-currency legs (different magnitudes) still pair — the whole point.
    func test_pairsTwoTransactions_withSharedPairId() throws {
        let out = txn("-4980", account: UUID())
        let inflow = txn("6900", account: UUID())
        try repo.save(out); try repo.save(inflow)

        try mark.execute(.init(firstId: out.id, secondId: inflow.id))

        let savedOut = try XCTUnwrap(repo.fetch(id: out.id))
        let savedIn = try XCTUnwrap(repo.fetch(id: inflow.id))
        XCTAssertNotNil(savedOut.transferPairId)
        XCTAssertEqual(savedOut.transferPairId, savedIn.transferPairId)
        XCTAssertEqual(savedOut.transferSource, .manual,
                       "hand-made pairs must carry manual provenance so sync never unlinks them")
        XCTAssertEqual(savedIn.transferSource, .manual)
    }

    func test_rejectsSameAccount() throws {
        let account = UUID()
        let out = txn("-100", account: account)
        let inflow = txn("100", account: account)
        try repo.save(out); try repo.save(inflow)
        XCTAssertThrowsError(try mark.execute(.init(firstId: out.id, secondId: inflow.id)))
    }

    func test_rejectsSameSign() throws {
        let a = txn("-100", account: UUID())
        let b = txn("-100", account: UUID())
        try repo.save(a); try repo.save(b)
        XCTAssertThrowsError(try mark.execute(.init(firstId: a.id, secondId: b.id)))
    }

    func test_rejectsAlreadyPaired() throws {
        let out = txn("-100", account: UUID())
        let inflow = txn("100", account: UUID())
        try repo.save(out); try repo.save(inflow)
        try mark.execute(.init(firstId: out.id, secondId: inflow.id))

        let other = txn("100", account: UUID())
        try repo.save(other)
        XCTAssertThrowsError(try mark.execute(.init(firstId: out.id, secondId: other.id)),
                             "a row already in a transfer can't be re-paired")
    }

    func test_unmark_clearsBothLegs() throws {
        let out = txn("-100", account: UUID())
        let inflow = txn("100", account: UUID())
        try repo.save(out); try repo.save(inflow)
        try mark.execute(.init(firstId: out.id, secondId: inflow.id))

        try unmark.execute(.init(id: out.id))

        XCTAssertNil(try XCTUnwrap(repo.fetch(id: out.id)).transferPairId)
        XCTAssertNil(try XCTUnwrap(repo.fetch(id: inflow.id)).transferPairId)
        XCTAssertNil(try XCTUnwrap(repo.fetch(id: out.id)).transferSource)
        XCTAssertNil(try XCTUnwrap(repo.fetch(id: inflow.id)).transferSource)
    }
}

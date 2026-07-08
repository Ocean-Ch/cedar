import XCTest
@testable import Cedar

/// Review-UI acknowledgement: clears the unseen flag, leaves the row exactly
/// as it was otherwise (uncategorized rows stay uncategorized).
final class MarkSeenUseCaseTests: XCTestCase {

    private var transactionsRepo: MockTransactionRepository!
    private var sut: MarkSeenUseCase!

    override func setUp() {
        super.setUp()
        transactionsRepo = MockTransactionRepository()
        sut = MarkSeenUseCase(transactions: transactionsRepo)
    }

    override func tearDown() {
        transactionsRepo = nil; sut = nil
        super.tearDown()
    }

    // MARK: - Helpers

    @discardableResult
    private func saveTxn(categoryId: UUID? = nil,
                         needsReview: Bool = true,
                         categorySource: CategorySource? = nil) -> UUID {
        let id = UUID()
        try! transactionsRepo.save(Transaction(
            id: id, createdAt: Date(), accountId: UUID(), amount: -10, date: Date(),
            merchant: "Merchant", categoryId: categoryId, isPending: false,
            importSource: "plaid", needsReview: needsReview,
            categorySource: categorySource))
        return id
    }

    private func txn(_ id: UUID) -> Transaction? {
        transactionsRepo.saved.first { $0.id == id }
    }

    // MARK: - Tests

    func test_markSeen_clearsFlag_leavesRowUncategorized() throws {
        let id = saveTxn()

        let output = try sut.execute(.init(ids: [id]))

        XCTAssertEqual(output, .init(marked: 1))
        let seen = try XCTUnwrap(txn(id))
        XCTAssertFalse(seen.needsReview)
        XCTAssertNil(seen.categoryId)
        XCTAssertNil(seen.categorySource)
    }

    func test_markSeen_batch_skipsAlreadySeenAndMissingRows() throws {
        let unseen = saveTxn()
        let alreadySeen = saveTxn(needsReview: false)
        let missing = UUID()

        let output = try sut.execute(.init(ids: [unseen, alreadySeen, missing]))

        XCTAssertEqual(output, .init(marked: 1))
        XCTAssertFalse(try XCTUnwrap(txn(unseen)).needsReview)
    }
}

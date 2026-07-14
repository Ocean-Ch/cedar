import XCTest
@testable import Cedar

/// Coverage for the category set/clear paths — provenance stamping and the
/// review-flag transitions that hang off them.
final class UpdateTransactionUseCaseTests: XCTestCase {

    private var repo: MockTransactionRepository!
    private var update: UpdateTransactionUseCase!

    override func setUp() {
        super.setUp()
        repo = MockTransactionRepository()
        update = UpdateTransactionUseCase(transactions: repo, tags: MockTagRepository())
    }

    override func tearDown() {
        repo = nil; update = nil
        super.tearDown()
    }

    private func savedTxn(categoryId: UUID? = nil, categorySource: CategorySource? = nil) -> Transaction {
        let txn = Transaction(
            id: UUID(), createdAt: Date(), accountId: UUID(), amount: -10,
            date: Date(), merchant: "t",
            categoryId: categoryId, categorySource: categorySource)
        try! repo.save(txn)
        return txn
    }

    func test_setCategory_stampsManualAndResolvesReview() throws {
        let txn = savedTxn()
        let categoryId = UUID()

        let updated = try update.execute(.init(id: txn.id, categoryId: categoryId))

        XCTAssertEqual(updated.categoryId, categoryId)
        XCTAssertEqual(updated.categorySource, .manual)
        XCTAssertFalse(updated.needsReview)
    }

    func test_clearCategory_uncategorizesAndReentersReview() throws {
        let txn = savedTxn(categoryId: UUID(), categorySource: .manual)

        let updated = try update.execute(.init(id: txn.id, clearCategory: true))

        XCTAssertNil(updated.categoryId)
        XCTAssertNil(updated.categorySource)
        XCTAssertTrue(updated.needsReview, "an uncategorized row goes back to the review queue")
        XCTAssertEqual(try repo.fetch(id: txn.id)?.categoryId, nil, "the clear must persist")
    }

    func test_setAndClearTogether_isRejected() throws {
        let txn = savedTxn()
        XCTAssertThrowsError(
            try update.execute(.init(id: txn.id, categoryId: UUID(), clearCategory: true)))
    }
}

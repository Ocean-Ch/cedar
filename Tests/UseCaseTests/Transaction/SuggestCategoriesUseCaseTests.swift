import XCTest
@testable import Cedar

/// The repeatable backfill pass. Uses mock repositories (the mock transaction
/// repo honors the `needsReview` + `isUncategorized` filter, matching GRDB).
final class SuggestCategoriesUseCaseTests: XCTestCase {

    private var transactionsRepo: MockTransactionRepository!
    private var categoriesRepo: MockCategoryRepository!
    private var sut: SuggestCategoriesUseCase!

    override func setUp() {
        super.setUp()
        transactionsRepo = MockTransactionRepository()
        categoriesRepo = MockCategoryRepository()
        sut = SuggestCategoriesUseCase(transactions: transactionsRepo, categories: categoriesRepo)
    }

    override func tearDown() {
        transactionsRepo = nil; categoriesRepo = nil; sut = nil
        super.tearDown()
    }

    // MARK: - Helpers

    private func systemId(_ name: String) -> UUID {
        SystemCategories.all.first { $0.name == name }!.id
    }

    /// Seed the live category set, optionally omitting some by name (to model a
    /// user having deleted a default).
    private func seedCategories(excluding excluded: Set<String> = []) {
        for seed in SystemCategories.all where !excluded.contains(seed.name) {
            try! categoriesRepo.save(CedarCategory(
                id: seed.id, createdAt: Date(), name: seed.name, color: seed.color,
                icon: seed.icon, parentCategoryId: nil, isSystem: true, kind: seed.kind))
        }
    }

    @discardableResult
    private func saveTxn(plaidCategory: String?, categoryId: UUID? = nil,
                         needsReview: Bool = true) -> UUID {
        let id = UUID()
        try! transactionsRepo.save(Transaction(
            id: id, createdAt: Date(), accountId: UUID(), amount: -10, date: Date(),
            merchant: "Merchant", categoryId: categoryId, isPending: false,
            plaidTransactionId: "p-\(id.uuidString)", importSource: "plaid",
            needsReview: needsReview, plaidCategory: plaidCategory))
        return id
    }

    private func categoryId(of txnId: UUID) -> UUID? {
        transactionsRepo.saved.first { $0.id == txnId }?.categoryId
    }

    // MARK: - Tests

    func test_execute_categorizesMappableReviewRow() throws {
        seedCategories()
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 1, categorized: 1))
        XCTAssertEqual(categoryId(of: id), systemId("Groceries"))
    }

    func test_execute_leavesTransferRowUncategorized() throws {
        seedCategories()
        let id = saveTxn(plaidCategory: "TRANSFER_OUT_WITHDRAWAL")

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 1, categorized: 0))
        XCTAssertNil(categoryId(of: id))
    }

    func test_execute_skipsAlreadyCategorizedRow() throws {
        seedCategories()
        // Already has a category — outside the uncategorized backlog entirely.
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES",
                         categoryId: systemId("Shopping"))

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 0, categorized: 0))
        XCTAssertEqual(categoryId(of: id), systemId("Shopping"))
    }

    func test_execute_skipsReviewedRow() throws {
        seedCategories()
        // Reviewed (needsReview == false) — not part of the backlog.
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES", needsReview: false)

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 0, categorized: 0))
        XCTAssertNil(categoryId(of: id))
    }

    func test_execute_guardsAgainstDeletedCategory() throws {
        // User deleted "Groceries"; a row that maps there must stay uncategorized.
        seedCategories(excluding: ["Groceries"])
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 1, categorized: 0))
        XCTAssertNil(categoryId(of: id))
    }

    func test_execute_isIdempotent() throws {
        seedCategories()
        saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let first = try sut.execute()
        let second = try sut.execute()

        XCTAssertEqual(first, .init(scanned: 1, categorized: 1))
        // Second run: the row now has a category, so it's out of the backlog.
        XCTAssertEqual(second, .init(scanned: 0, categorized: 0))
    }
}

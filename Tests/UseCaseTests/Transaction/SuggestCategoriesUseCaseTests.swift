import XCTest
@testable import Cedar

/// The repeatable backfill pass — now the full pipeline (rules, then the
/// Plaid map) over the review backlog, plus the explicit re-apply scope.
/// Uses mock repositories (the mock transaction repo honors the
/// `needsReview` + `isUncategorized` filter, matching GRDB).
final class SuggestCategoriesUseCaseTests: XCTestCase {

    private var transactionsRepo: MockTransactionRepository!
    private var categoriesRepo: MockCategoryRepository!
    private var rulesRepo: MockRuleRepository!
    private var tagsRepo: MockTagRepository!
    private var accountsRepo: MockAccountRepository!
    private var sut: SuggestCategoriesUseCase!

    override func setUp() {
        super.setUp()
        transactionsRepo = MockTransactionRepository()
        categoriesRepo = MockCategoryRepository()
        rulesRepo = MockRuleRepository()
        tagsRepo = MockTagRepository()
        accountsRepo = MockAccountRepository()
        sut = SuggestCategoriesUseCase(
            transactions: transactionsRepo, categories: categoriesRepo,
            rules: rulesRepo, tags: tagsRepo, accounts: accountsRepo)
    }

    override func tearDown() {
        transactionsRepo = nil; categoriesRepo = nil; rulesRepo = nil; tagsRepo = nil
        accountsRepo = nil; sut = nil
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

    private func seedRule(merchantContains needle: String, category: UUID) {
        try! rulesRepo.save(Rule(
            id: UUID(), createdAt: Date(), name: "Rule",
            condition: .merchantContains(needle),
            action: .setCategory(category),
            priority: 0, isActive: true))
    }

    @discardableResult
    private func saveTxn(plaidCategory: String?, categoryId: UUID? = nil,
                         merchant: String = "Merchant",
                         needsReview: Bool = true,
                         categorySource: CategorySource? = nil,
                         transferPairId: UUID? = nil) -> UUID {
        let id = UUID()
        try! transactionsRepo.save(Transaction(
            id: id, createdAt: Date(), accountId: UUID(), amount: -10, date: Date(),
            merchant: merchant, categoryId: categoryId, transferPairId: transferPairId,
            isPending: false, plaidTransactionId: "p-\(id.uuidString)",
            importSource: "plaid", needsReview: needsReview,
            plaidCategory: plaidCategory, categorySource: categorySource))
        return id
    }

    private func txn(_ id: UUID) -> Transaction? {
        transactionsRepo.saved.first { $0.id == id }
    }

    // MARK: - Backlog scope (default)

    func test_backlog_categorizesMappableRow_trustedAndCleared() throws {
        seedCategories()
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 1, categorized: 1, recategorized: 0))
        XCTAssertEqual(txn(id)?.categoryId, systemId("Groceries"))
        XCTAssertEqual(txn(id)?.categorySource, .plaid)
        // Map output is trusted: the row no longer needs the user's attention.
        XCTAssertEqual(txn(id)?.needsReview, false)
    }

    func test_backlog_ruleWinsOverMap_andClearsReview() throws {
        seedCategories()
        seedRule(merchantContains: "costco", category: systemId("Groceries"))
        // The map would say Shopping; the rule must win and be trusted.
        let id = saveTxn(plaidCategory: "GENERAL_MERCHANDISE_SUPERSTORES", merchant: "Costco")

        let out = try sut.execute()

        XCTAssertEqual(out.categorized, 1)
        XCTAssertEqual(txn(id)?.categoryId, systemId("Groceries"))
        XCTAssertEqual(txn(id)?.categorySource, .rule)
        XCTAssertEqual(txn(id)?.needsReview, false)
    }

    func test_backlog_leavesTransferClassRowUncategorized() throws {
        seedCategories()
        let id = saveTxn(plaidCategory: "TRANSFER_OUT_WITHDRAWAL")

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 1, categorized: 0, recategorized: 0))
        XCTAssertNil(txn(id)?.categoryId)
    }

    func test_backlog_skipsPairedTransferLeg() throws {
        seedCategories()
        saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES", transferPairId: UUID())

        let out = try sut.execute()

        XCTAssertEqual(out.scanned, 0)
    }

    func test_backlog_skipsAlreadyCategorizedRow() throws {
        seedCategories()
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES",
                         categoryId: systemId("Shopping"), categorySource: .manual)

        let out = try sut.execute()

        XCTAssertEqual(out.scanned, 0)
        XCTAssertEqual(txn(id)?.categoryId, systemId("Shopping"))
    }

    func test_backlog_includesSeenRow_andCategorizesIt() throws {
        // "Seen" parks a row out of the queue, but a later backfill (e.g. a
        // new rule, or a mappable PFC arriving) should still place it.
        seedCategories()
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES", needsReview: false)

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 1, categorized: 1, recategorized: 0))
        XCTAssertEqual(txn(id)?.categoryId, systemId("Groceries"))
        XCTAssertEqual(txn(id)?.needsReview, false)
    }

    func test_backlog_noMatch_keepsSeenRowSeen() throws {
        seedCategories()
        let id = saveTxn(plaidCategory: nil, needsReview: false)

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 1, categorized: 0, recategorized: 0))
        XCTAssertNil(txn(id)?.categoryId)
        XCTAssertEqual(txn(id)?.needsReview, false)
    }

    func test_backlog_guardsAgainstDeletedCategory() throws {
        // User deleted "Groceries"; a row that maps there must stay uncategorized.
        seedCategories(excluding: ["Groceries"])
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let out = try sut.execute()

        XCTAssertEqual(out, .init(scanned: 1, categorized: 0, recategorized: 0))
        XCTAssertNil(txn(id)?.categoryId)
    }

    func test_backlog_isIdempotent() throws {
        seedCategories()
        saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let first = try sut.execute()
        let second = try sut.execute()

        XCTAssertEqual(first.categorized, 1)
        // Second run: the row now has a category, so it's out of the backlog.
        XCTAssertEqual(second, .init(scanned: 0, categorized: 0, recategorized: 0))
    }

    // MARK: - Re-apply scope

    func test_reapply_rederivesPlaidCategorizedRow_whenRuleNowMatches() throws {
        seedCategories()
        seedRule(merchantContains: "cycle gear", category: systemId("Shopping"))
        // Previously auto-mapped into Housing (the known map quirk).
        let id = saveTxn(plaidCategory: "HOME_IMPROVEMENT_HARDWARE",
                         categoryId: systemId("Housing"),
                         merchant: "Cycle Gear", categorySource: .plaid)

        let out = try sut.execute(scope: .reapplyToAutoCategorized)

        XCTAssertEqual(out.recategorized, 1)
        XCTAssertEqual(txn(id)?.categoryId, systemId("Shopping"))
        XCTAssertEqual(txn(id)?.categorySource, .rule)
        XCTAssertEqual(txn(id)?.needsReview, false)
    }

    func test_reapply_neverTouchesManualRow() throws {
        seedCategories()
        seedRule(merchantContains: "merchant", category: systemId("Shopping"))
        let id = saveTxn(plaidCategory: nil, categoryId: systemId("Dining Out"),
                         needsReview: false, categorySource: .manual)

        let out = try sut.execute(scope: .reapplyToAutoCategorized)

        XCTAssertEqual(out.recategorized, 0)
        XCTAssertEqual(txn(id)?.categoryId, systemId("Dining Out"))
        XCTAssertEqual(txn(id)?.categorySource, .manual)
    }

    func test_reapply_keepsPlaidCategory_whenNoRuleApplies() throws {
        seedCategories()
        let id = saveTxn(plaidCategory: "FOOD_AND_DRINK_GROCERIES",
                         categoryId: systemId("Groceries"), categorySource: .plaid)

        let out = try sut.execute(scope: .reapplyToAutoCategorized)

        XCTAssertEqual(out.recategorized, 0)
        XCTAssertEqual(txn(id)?.categoryId, systemId("Groceries"))
        XCTAssertEqual(txn(id)?.categorySource, .plaid)
    }

    // MARK: - Rule side effects

    func test_backlog_appliesRuleTags_mergedWithExisting() throws {
        seedCategories()
        let existingTag = UUID()
        let ruleTag = UUID()
        try! tagsRepo.save(Tag(id: existingTag, createdAt: Date(), name: "existing"))
        try! tagsRepo.save(Tag(id: ruleTag, createdAt: Date(), name: "from-rule"))
        try! rulesRepo.save(Rule(
            id: UUID(), createdAt: Date(), name: "Tag it",
            condition: .merchantContains("merchant"),
            action: .addTag(ruleTag),
            priority: 0, isActive: true))
        let id = saveTxn(plaidCategory: nil)
        try! tagsRepo.setTags([existingTag], for: id)

        _ = try sut.execute()

        XCTAssertEqual(tagsRepo.tagAssignments[id], [existingTag, ruleTag])
    }
}

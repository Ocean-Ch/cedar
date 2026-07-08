import XCTest
@testable import Cedar

/// Deleting a category must leave both transactions and rules consistent:
/// transactions are reassigned (or returned to the review backlog), and rules
/// targeting the category are retargeted or deactivated — never left dangling.
final class DeleteCategoryUseCaseTests: XCTestCase {

    private var categoriesRepo: MockCategoryRepository!
    private var transactionsRepo: MockTransactionRepository!
    private var rulesRepo: MockRuleRepository!
    private var sut: DeleteCategoryUseCase!

    private var groceries: CedarCategory!
    private var shopping: CedarCategory!

    override func setUp() {
        super.setUp()
        categoriesRepo = MockCategoryRepository()
        transactionsRepo = MockTransactionRepository()
        rulesRepo = MockRuleRepository()
        sut = DeleteCategoryUseCase(
            categories: categoriesRepo, transactions: transactionsRepo, rules: rulesRepo)

        groceries = CedarCategory(id: UUID(), createdAt: Date(), name: "Groceries",
                                  color: "green", icon: "cart.fill",
                                  parentCategoryId: nil, isSystem: false, kind: .expense)
        shopping = CedarCategory(id: UUID(), createdAt: Date(), name: "Shopping",
                                 color: "blue", icon: "bag.fill",
                                 parentCategoryId: nil, isSystem: false, kind: .expense)
        try! categoriesRepo.save(groceries)
        try! categoriesRepo.save(shopping)
    }

    override func tearDown() {
        categoriesRepo = nil; transactionsRepo = nil; rulesRepo = nil; sut = nil
        groceries = nil; shopping = nil
        super.tearDown()
    }

    private func seedRule(action: RuleAction) -> UUID {
        let rule = Rule(id: UUID(), createdAt: Date(), name: "r",
                        condition: .merchantContains("x"), action: action,
                        priority: 0, isActive: true)
        try! rulesRepo.save(rule)
        return rule.id
    }

    @discardableResult
    private func seedTxn(categoryId: UUID?, source: CategorySource?) -> UUID {
        let id = UUID()
        try! transactionsRepo.save(Transaction(
            id: id, createdAt: Date(), accountId: UUID(), amount: -10, date: Date(),
            merchant: "Merchant", categoryId: categoryId, needsReview: false,
            categorySource: source))
        return id
    }

    private func txn(_ id: UUID) -> Transaction? {
        transactionsRepo.saved.first { $0.id == id }
    }

    private func rule(_ id: UUID) -> Rule? {
        rulesRepo.saved.first { $0.id == id }
    }

    // MARK: - Rules

    func test_delete_withReassign_retargetsRule() throws {
        let ruleId = seedRule(action: .setCategory(groceries.id))

        try sut.execute(.init(id: groceries.id, reassignTo: shopping.id))

        XCTAssertEqual(rule(ruleId)?.action, .setCategory(shopping.id))
        XCTAssertEqual(rule(ruleId)?.isActive, true)
    }

    func test_delete_withoutReassign_deactivatesRule_keepsIt() throws {
        let ruleId = seedRule(action: .setCategory(groceries.id))

        try sut.execute(.init(id: groceries.id, reassignTo: nil))

        XCTAssertEqual(rule(ruleId)?.isActive, false)
        XCTAssertEqual(rule(ruleId)?.action, .setCategory(groceries.id))
        XCTAssertTrue(rulesRepo.deleted.isEmpty)
    }

    func test_delete_leavesUnrelatedRulesAlone() throws {
        let otherCategory = seedRule(action: .setCategory(shopping.id))
        let tagRule = seedRule(action: .addTag(UUID()))

        try sut.execute(.init(id: groceries.id, reassignTo: nil))

        XCTAssertEqual(rule(otherCategory)?.isActive, true)
        XCTAssertEqual(rule(tagRule)?.isActive, true)
    }

    // MARK: - Transactions

    func test_delete_withoutReassign_returnsTxnToReviewBacklog() throws {
        let txnId = seedTxn(categoryId: groceries.id, source: .plaid)

        try sut.execute(.init(id: groceries.id, reassignTo: nil))

        XCTAssertNil(txn(txnId)?.categoryId)
        XCTAssertNil(txn(txnId)?.categorySource)
        XCTAssertEqual(txn(txnId)?.needsReview, true)
    }

    func test_delete_withReassign_keepsSourceAndReviewState() throws {
        let txnId = seedTxn(categoryId: groceries.id, source: .manual)

        try sut.execute(.init(id: groceries.id, reassignTo: shopping.id))

        XCTAssertEqual(txn(txnId)?.categoryId, shopping.id)
        XCTAssertEqual(txn(txnId)?.categorySource, .manual)
        XCTAssertEqual(txn(txnId)?.needsReview, false)
    }
}

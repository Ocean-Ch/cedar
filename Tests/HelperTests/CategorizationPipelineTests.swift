import XCTest
@testable import Cedar

/// The layered order and its contracts: L1 rules beat L2 map, each layer only
/// fills nil, sources are stamped, and any categorization clears the unseen
/// flag while a no-match preserves it (new imports stay unseen; rows the user
/// marked seen stay seen). Pure — no repositories.
final class CategorizationPipelineTests: XCTestCase {

    private let groceries = SystemCategories.all.first { $0.name == "Groceries" }!.id
    private let dining = SystemCategories.all.first { $0.name == "Dining Out" }!.id
    // Qualified: XCTest drags in the ObjC runtime's `Category` typedef.
    private var liveCategories: [UUID: Cedar.Category] {
        var map: [UUID: Cedar.Category] = [:]
        for seed in SystemCategories.all {
            map[seed.id] = Cedar.Category(
                id: seed.id, createdAt: SystemCategories.seedCreatedAt,
                name: seed.name, color: seed.color, icon: seed.icon,
                parentCategoryId: nil, isSystem: true, kind: seed.kind)
        }
        return map
    }

    /// Defaults model a fresh import: uncategorized and unseen.
    private func txn(merchant: String = "Merchant", amount: Decimal = -10,
                     accountId: UUID = UUID(),
                     categoryId: UUID? = nil, plaidCategory: String? = nil,
                     needsReview: Bool = true,
                     categorySource: CategorySource? = nil) -> Transaction {
        Transaction(id: UUID(), createdAt: Date(), accountId: accountId, amount: amount,
                    date: Date(), merchant: merchant, categoryId: categoryId,
                    needsReview: needsReview,
                    plaidCategory: plaidCategory, categorySource: categorySource)
    }

    private func rule(_ condition: RuleCondition, _ action: RuleAction,
                      priority: Int = 0, isActive: Bool = true) -> Rule {
        Rule(id: UUID(), createdAt: Date(), name: "r", condition: condition,
             action: action, priority: priority, isActive: isActive)
    }

    // MARK: - Layer order

    func test_ruleBeatsMap_stampsRuleSource_andSkipsReview() {
        let rules = [rule(.merchantContains("costco"), .setCategory(groceries))]
        // The map alone would place this in Shopping.
        let input = txn(merchant: "Costco", plaidCategory: "GENERAL_MERCHANDISE_SUPERSTORES")

        let (result, _) = CategorizationPipeline.run(input, rules: rules, categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertEqual(result.categoryId, groceries)
        XCTAssertEqual(result.categorySource, .rule)
        XCTAssertFalse(result.needsReview)
    }

    func test_mapFillsWhenNoRuleMatches_trustedAndCleared() {
        let input = txn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let (result, _) = CategorizationPipeline.run(input, rules: [], categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertEqual(result.categoryId, groceries)
        XCTAssertEqual(result.categorySource, .plaid)
        XCTAssertFalse(result.needsReview)
    }

    func test_nothingMatches_freshImportStaysUnseen() {
        let input = txn(plaidCategory: nil)

        let (result, _) = CategorizationPipeline.run(input, rules: [], categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertNil(result.categoryId)
        XCTAssertNil(result.categorySource)
        XCTAssertTrue(result.needsReview)
    }

    func test_nothingMatches_seenRowStaysSeen() {
        // A backfill pass (e.g. after creating an unrelated rule) must not
        // flip a row the user already marked as seen back to unseen.
        let input = txn(plaidCategory: nil, needsReview: false)

        let (result, _) = CategorizationPipeline.run(input, rules: [], categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertNil(result.categoryId)
        XCTAssertFalse(result.needsReview)
    }

    // MARK: - Guards

    func test_ruleTargetingDeletedCategory_fallsThroughToMap() {
        let deleted = UUID()
        let rules = [rule(.merchantContains("merchant"), .setCategory(deleted))]
        let input = txn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let (result, _) = CategorizationPipeline.run(input, rules: rules, categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertEqual(result.categoryId, groceries)
        XCTAssertEqual(result.categorySource, .plaid)
    }

    func test_mapTargetingDeletedCategory_degradesToNoSuggestion() {
        let input = txn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")
        let withoutGroceries = liveCategories.filter { $0.key != groceries }

        let (result, _) = CategorizationPipeline.run(
            input, rules: [], categoriesById: withoutGroceries, accountTypesById: [:])

        XCTAssertNil(result.categoryId)
        XCTAssertTrue(result.needsReview)
    }

    // MARK: - L2 sign guard

    /// The GST-credit case: Plaid labels a government deposit `OTHER_OTHER`,
    /// which maps to an expense-kind category. Money-in must not silently
    /// file under spending on a depository account — it queues for review.
    func test_map_positiveAmountToExpenseKind_onDepository_goesToReviewInstead() {
        let chequing = UUID()
        let input = txn(amount: 110.18, accountId: chequing, plaidCategory: "OTHER_OTHER")

        let (result, _) = CategorizationPipeline.run(
            input, rules: [], categoriesById: liveCategories,
            accountTypesById: [chequing: .chequing])

        XCTAssertNil(result.categoryId)
        XCTAssertNil(result.categorySource)
        XCTAssertTrue(result.needsReview, "a sign-mismatched map hit must stay in the review queue")
    }

    /// A positive amount on a *credit* account is a refund netting against
    /// the expense category — the map should still apply there.
    func test_map_positiveAmountToExpenseKind_onCredit_stillApplies() {
        let card = UUID()
        let input = txn(amount: 42.50, accountId: card, plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let (result, _) = CategorizationPipeline.run(
            input, rules: [], categoriesById: liveCategories,
            accountTypesById: [card: .credit])

        XCTAssertEqual(result.categoryId, groceries)
        XCTAssertEqual(result.categorySource, .plaid)
    }

    /// User rules are explicit intent — the sign guard never blocks L1.
    func test_rule_positiveAmountToExpenseKind_isNotGuarded() {
        let chequing = UUID()
        let rules = [rule(.merchantContains("costco"), .setCategory(groceries))]
        let input = txn(merchant: "Costco", amount: 25, accountId: chequing)

        let (result, _) = CategorizationPipeline.run(
            input, rules: rules, categoriesById: liveCategories,
            accountTypesById: [chequing: .chequing])

        XCTAssertEqual(result.categoryId, groceries)
        XCTAssertEqual(result.categorySource, .rule)
    }

    // MARK: - Pre-categorized rows

    func test_arrivedCategorized_passesThroughUntouched() {
        let input = txn(categoryId: dining, needsReview: false, categorySource: .manual)

        let (result, _) = CategorizationPipeline.run(input, rules: [], categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertEqual(result.categoryId, dining)
        XCTAssertEqual(result.categorySource, .manual)
        XCTAssertFalse(result.needsReview)
    }

    func test_arrivedCategorized_rulesStillRenameAndTag() {
        let tagId = UUID()
        let rules = [
            rule(.merchantContains("STARBUCKS #1234"), .setMerchantName("Starbucks"), priority: 0),
            rule(.merchantContains("starbucks"), .addTag(tagId), priority: 1),
        ]
        let input = txn(merchant: "STARBUCKS #1234", categoryId: dining, categorySource: .manual)

        let (result, tagIds) = CategorizationPipeline.run(input, rules: rules, categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertEqual(result.merchant, "Starbucks")
        XCTAssertEqual(tagIds, [tagId])
        XCTAssertEqual(result.categoryId, dining)
    }

    // MARK: - Rule mechanics through the pipeline

    func test_priorityOrder_firstCategoryWins() {
        let rules = [
            rule(.merchantContains("shop"), .setCategory(dining), priority: 1),
            rule(.merchantContains("shop"), .setCategory(groceries), priority: 0),
        ]
        let input = txn(merchant: "Shop")

        let (result, _) = CategorizationPipeline.run(input, rules: rules, categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertEqual(result.categoryId, groceries)
    }

    func test_inactiveRule_isIgnored() {
        let rules = [rule(.merchantContains("merchant"), .setCategory(groceries), isActive: false)]

        let (result, _) = CategorizationPipeline.run(txn(), rules: rules, categoriesById: liveCategories, accountTypesById: [:])

        XCTAssertNil(result.categoryId)
    }
}

import XCTest
@testable import Cedar

/// The layered order and its contracts: L1 rules beat L2 map, each layer only
/// fills nil, sources are stamped, and any categorization clears the unseen
/// flag while a no-match preserves it (new imports stay unseen; rows the user
/// marked seen stay seen). Pure — no repositories.
final class CategorizationPipelineTests: XCTestCase {

    private let groceries = SystemCategories.all.first { $0.name == "Groceries" }!.id
    private let dining = SystemCategories.all.first { $0.name == "Dining Out" }!.id
    private var liveIds: Set<UUID> { Set(SystemCategories.all.map { $0.id }) }

    /// Defaults model a fresh import: uncategorized and unseen.
    private func txn(merchant: String = "Merchant", amount: Decimal = -10,
                     categoryId: UUID? = nil, plaidCategory: String? = nil,
                     needsReview: Bool = true,
                     categorySource: CategorySource? = nil) -> Transaction {
        Transaction(id: UUID(), createdAt: Date(), accountId: UUID(), amount: amount,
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

        let (result, _) = CategorizationPipeline.run(input, rules: rules, validCategoryIds: liveIds)

        XCTAssertEqual(result.categoryId, groceries)
        XCTAssertEqual(result.categorySource, .rule)
        XCTAssertFalse(result.needsReview)
    }

    func test_mapFillsWhenNoRuleMatches_trustedAndCleared() {
        let input = txn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let (result, _) = CategorizationPipeline.run(input, rules: [], validCategoryIds: liveIds)

        XCTAssertEqual(result.categoryId, groceries)
        XCTAssertEqual(result.categorySource, .plaid)
        XCTAssertFalse(result.needsReview)
    }

    func test_nothingMatches_freshImportStaysUnseen() {
        let input = txn(plaidCategory: nil)

        let (result, _) = CategorizationPipeline.run(input, rules: [], validCategoryIds: liveIds)

        XCTAssertNil(result.categoryId)
        XCTAssertNil(result.categorySource)
        XCTAssertTrue(result.needsReview)
    }

    func test_nothingMatches_seenRowStaysSeen() {
        // A backfill pass (e.g. after creating an unrelated rule) must not
        // flip a row the user already marked as seen back to unseen.
        let input = txn(plaidCategory: nil, needsReview: false)

        let (result, _) = CategorizationPipeline.run(input, rules: [], validCategoryIds: liveIds)

        XCTAssertNil(result.categoryId)
        XCTAssertFalse(result.needsReview)
    }

    // MARK: - Guards

    func test_ruleTargetingDeletedCategory_fallsThroughToMap() {
        let deleted = UUID()
        let rules = [rule(.merchantContains("merchant"), .setCategory(deleted))]
        let input = txn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")

        let (result, _) = CategorizationPipeline.run(input, rules: rules, validCategoryIds: liveIds)

        XCTAssertEqual(result.categoryId, groceries)
        XCTAssertEqual(result.categorySource, .plaid)
    }

    func test_mapTargetingDeletedCategory_degradesToNoSuggestion() {
        let input = txn(plaidCategory: "FOOD_AND_DRINK_GROCERIES")
        let withoutGroceries = liveIds.subtracting([groceries])

        let (result, _) = CategorizationPipeline.run(input, rules: [], validCategoryIds: withoutGroceries)

        XCTAssertNil(result.categoryId)
        XCTAssertTrue(result.needsReview)
    }

    // MARK: - Pre-categorized rows

    func test_arrivedCategorized_passesThroughUntouched() {
        let input = txn(categoryId: dining, needsReview: false, categorySource: .manual)

        let (result, _) = CategorizationPipeline.run(input, rules: [], validCategoryIds: liveIds)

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

        let (result, tagIds) = CategorizationPipeline.run(input, rules: rules, validCategoryIds: liveIds)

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

        let (result, _) = CategorizationPipeline.run(input, rules: rules, validCategoryIds: liveIds)

        XCTAssertEqual(result.categoryId, groceries)
    }

    func test_inactiveRule_isIgnored() {
        let rules = [rule(.merchantContains("merchant"), .setCategory(groceries), isActive: false)]

        let (result, _) = CategorizationPipeline.run(txn(), rules: rules, validCategoryIds: liveIds)

        XCTAssertNil(result.categoryId)
    }
}

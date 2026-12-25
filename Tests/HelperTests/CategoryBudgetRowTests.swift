import XCTest
@testable import Cedar

final class CategoryBudgetRowTests: XCTestCase {

    private let now = Date()

    private func category(_ name: String) -> Cedar.Category {
        Cedar.Category(id: UUID(), createdAt: now, name: name, color: "blue", icon: "tag",
                       parentCategoryId: nil, isSystem: false, kind: .expense)
    }

    private func summary(
        _ spent: Decimal, of limit: Decimal, category: UUID, period: BudgetPeriod = .monthly
    ) -> BudgetSummary {
        BudgetSummaryCalculator.summarize(
            budget: Budget(id: UUID(), createdAt: now, categoryId: category, amount: limit, period: period,
                           startDate: now, endDate: nil, rollover: false, alertThreshold: 0.8),
            spent: spent
        )
    }

    private func rows(_ summaries: [BudgetSummary], _ categories: [Cedar.Category]) -> [CategoryBudgetRow] {
        CategoryBudgetRow.rows(
            for: BudgetOverview(summaries: summaries, asOf: now, now: now),
            categories: Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        )
    }

    func test_rows_severalBudgets_mostUsedFirst() {
        let dining = category("Dining Out"), groceries = category("Groceries")
        let result = rows(
            [summary(422, of: 650, category: groceries.id), summary(190, of: 100, category: dining.id)],
            [dining, groceries]
        )
        XCTAssertEqual(result.map(\.category.name), ["Dining Out", "Groceries"])
    }

    func test_rows_weeklyAndMonthlyOnOneCategory_haveDistinctIds() {
        let dining = category("Dining Out")
        let result = rows(
            [summary(50, of: 100, category: dining.id), summary(20, of: 30, category: dining.id, period: .weekly)],
            [dining]
        )
        XCTAssertEqual(Set(result.map(\.id)).count, 2)
    }

    func test_rows_categoryGone_isLeftOut() {
        XCTAssertTrue(rows([summary(50, of: 100, category: UUID())], []).isEmpty)
    }

    func test_detail_weeklyNearLimit_namesTheWindowAndWarns() {
        let dining = category("Dining Out")
        let result = rows([summary(90, of: 100, category: dining.id, period: .weekly)], [dining])
        XCTAssertTrue(result[0].entry.detail.hasSuffix(" this week · nearly spent"))
    }
}

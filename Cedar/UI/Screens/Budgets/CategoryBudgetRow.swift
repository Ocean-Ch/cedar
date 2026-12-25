import Foundation

// MARK: - CategoryBudgetRow
// One budget with the category it limits — a card on the Budgets screen, a
// row in the Dashboard's Budget Health card.

struct CategoryBudgetRow: Identifiable {
    let category: Category
    let entry: BudgetOverview.Entry

    /// The budget's, not the category's: a category can have a weekly budget
    /// and a monthly one.
    var id: UUID { entry.id }
    var budget: Budget { entry.budget }

    /// The overview's budgets in its order, most used first.
    static func rows(for overview: BudgetOverview, categories: [UUID: Category]) -> [CategoryBudgetRow] {
        overview.entries.compactMap { entry in
            categories[entry.budget.categoryId].map { CategoryBudgetRow(category: $0, entry: entry) }
        }
    }
}

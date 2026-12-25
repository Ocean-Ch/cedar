import Foundation

// MARK: - CategoryBudgetRow
// Row model for the Budgets tab's Allocation Ledger — pairs the Category
// being budgeted with its spend summary and the underlying Budget (so the
// edit / delete flows have the id without re-fetching).

struct CategoryBudgetRow: Identifiable {
    let id: UUID
    let category: Category
    let summary: CategorySpendSummary
    let budget: Budget
}

// Identity is the row's category, so a row can be a navigation value.
extension CategoryBudgetRow: Hashable {
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

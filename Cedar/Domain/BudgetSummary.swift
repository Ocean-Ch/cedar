import Foundation

// MARK: - BudgetSummary
// Snapshot of a single budget's spending state at a point in time —
// the budget itself plus derived spent / remaining / utilization fields.
// Lives at the Domain layer (not nested inside a use case) so any use
// case or helper can produce it and any caller can consume it without
// reaching across use-case boundaries.

struct BudgetSummary: Equatable {
    let budget: Budget
    let spent: Decimal
    let remaining: Decimal
    let percentUsed: Decimal
    let isOverBudget: Bool
}

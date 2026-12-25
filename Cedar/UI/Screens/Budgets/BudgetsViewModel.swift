import SwiftUI

// MARK: - BudgetsViewModel
// Owns the data behind the Budgets tab: the Allocation Ledger (only the
// categories that actually have a budget) and the monthly total above it.

@Observable
final class BudgetsViewModel {

    // MARK: - State

    /// Only categories with a live budget. An unbudgeted category is hidden
    /// from the Allocation Ledger until the user assigns a limit.
    var categoryRows: [CategoryBudgetRow] = []
    /// Every budget with where it stands today, and the monthly ones as one.
    var overview: BudgetOverview = .empty
    /// True when at least one budget exists — drives the empty-state CTA on
    /// the Allocation Ledger and the hero copy.
    var hasBudgets: Bool = false
    var isLoading = false
    var errorMessage: String? = nil

    // MARK: - Use Cases

    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getAllBudgetSummariesUseCase: GetAllBudgetSummariesUseCase
    private let deleteBudgetUseCase: DeleteBudgetUseCase
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getCategoriesUseCase = container.getCategories
        self.getAllBudgetSummariesUseCase = container.getAllBudgetSummaries
        self.deleteBudgetUseCase = container.deleteBudget
    }

    // MARK: - Edit + Delete

    /// Spawns a fresh edit-mode viewmodel for a budget. Kept here (rather
    /// than on the row) so the View doesn't need to know about the
    /// container.
    /// A budget card's drill-in: its category's transactions in the
    /// budget's current period — exactly what the card's "spent" adds up.
    func makeCategoryTransactionsViewModel(for row: CategoryBudgetRow) -> CategoryTransactionsViewModel {
        let period = BudgetSummaryCalculator.interval(for: row.budget, asOf: Date())
        let formatter = DateIntervalFormatter()
        formatter.dateTemplate = "MMMd"
        return CategoryTransactionsViewModel(
            container: container,
            category: row.category,
            period: period,
            periodLabel: row.budget.period == .monthly
                ? period.start.formatted(.dateTime.month(.wide).year())
                : formatter.string(from: period.start, to: period.end.addingTimeInterval(-1))
        )
    }

    func makeEditViewModel(for budget: Budget) -> NewBudgetViewModel {
        NewBudgetViewModel(container: container, editing: budget)
    }

    @MainActor
    func deleteBudget(_ id: UUID) {
        do {
            try deleteBudgetUseCase.execute(.init(id: id))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Load

    @MainActor
    func load() {
        isLoading = true
        errorMessage = nil
        do {
            try loadBudgetState()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Private helpers

    /// Single source of truth for the Budgets tab. Rows come from the budgets,
    /// not from all categories, so an unbudgeted category never surfaces as a
    /// $0/$0 placeholder.
    @MainActor
    private func loadBudgetState() throws {
        let now = Date()
        let summaries = try getAllBudgetSummariesUseCase.execute(.init(asOf: now))
        hasBudgets = !summaries.isEmpty
        overview = BudgetOverview(summaries: summaries, asOf: now, now: now)

        let categories = try getCategoriesUseCase.execute(
            .init(includeSystem: true, parentId: nil, kind: .expense)
        )
        categoryRows = CategoryBudgetRow.rows(
            for: overview,
            categories: Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        )
    }
}

// MARK: - Preview support

extension BudgetsViewModel {
    static var preview: BudgetsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = BudgetsViewModel(container: container)

        let now = Date()
        let categories = [
            Category(id: UUID(), createdAt: now, name: "Housing & Utilities", color: "#173124",
                     icon: "house", parentCategoryId: nil, isSystem: false, kind: .expense),
            Category(id: UUID(), createdAt: now, name: "Food & Dining", color: "#77574d",
                     icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense),
        ]
        let figures: [(spent: Decimal, limit: Decimal)] = [(1200, 1500), (930, 800)]
        let summaries = zip(categories, figures).map { category, figure in
            BudgetSummaryCalculator.summarize(
                budget: Budget(id: UUID(), createdAt: now, categoryId: category.id, amount: figure.limit,
                               period: .monthly, startDate: now, endDate: nil, rollover: false, alertThreshold: 0.9),
                spent: figure.spent
            )
        }
        vm.hasBudgets = true
        vm.overview = BudgetOverview(summaries: summaries, asOf: now, now: now)
        vm.categoryRows = CategoryBudgetRow.rows(
            for: vm.overview,
            categories: Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        )
        return vm
    }
}

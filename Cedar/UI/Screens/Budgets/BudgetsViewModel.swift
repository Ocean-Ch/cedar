import SwiftUI

// MARK: - BudgetsViewModel
// Owns the data behind the Budgets tab: the Allocation Ledger grid of
// CategoryCards, the budget-health hero (rings + score + growth), and the
// shared utilization summary. The Categories tab no longer carries any
// budget concerns — see CategoriesViewModel for the taxonomy view.

@Observable
final class BudgetsViewModel {

    // MARK: - State

    var categoryRows: [CategoryBudgetRow] = []
    /// Distribution slices used by the hero rings — proportional to current
    /// month's spend per category. Color palette is unified via
    /// `TreeRingChart.makeSlices`.
    var treeRingSlices: [TreeRingSlice] = []
    var totalSpendFormatted: String = "$0"
    /// 0–100 composite budget health. Nil when no budgeted categories exist yet.
    var healthScore: Int? = nil
    /// Month-over-month spend change. Nil until historical comparison data is available.
    var growthIndex: Double? = nil
    var isLoading = false
    var errorMessage: String? = nil

    // MARK: - Use Cases

    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getAllBudgetSummariesUseCase: GetAllBudgetSummariesUseCase
    private let getSpendingByCategoryUseCase: GetSpendingByCategoryUseCase
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getCategoriesUseCase = container.getCategories
        self.getAllBudgetSummariesUseCase = container.getAllBudgetSummaries
        self.getSpendingByCategoryUseCase = container.getSpendingByCategory
    }

    // MARK: - Load

    @MainActor
    func load() {
        isLoading = true
        errorMessage = nil
        do {
            try loadCategoryRows()
            try loadTreeRingData()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Private helpers

    @MainActor
    private func loadCategoryRows() throws {
        // Budgets tab is expense-only — income categories don't have
        // allocations to manage.
        let categories = try getCategoriesUseCase.execute(
            .init(includeSystem: true, parentId: nil, kind: .expense)
        )

        let budgetSummaries = try getAllBudgetSummariesUseCase.execute(.init(asOf: Date()))
        let summaryByCategory = Dictionary(
            uniqueKeysWithValues: budgetSummaries.map { ($0.budget.categoryId, $0) }
        )

        categoryRows = categories.map { category in
            if let bs = summaryByCategory[category.id] {
                let summary = CategorySpendSummary(
                    spent: NSDecimalNumber(decimal: bs.spent).doubleValue,
                    budgeted: NSDecimalNumber(decimal: bs.budget.amount).doubleValue
                )
                return CategoryBudgetRow(id: category.id, category: category, summary: summary)
            } else {
                return CategoryBudgetRow(
                    id: category.id,
                    category: category,
                    summary: CategorySpendSummary(spent: 0, budgeted: 0)
                )
            }
        }

        healthScore = computeHealthScore(from: budgetSummaries)
    }

    /// Scores 0–100: how much of the total budget remains unspent.
    /// Returns nil when there are no budgeted categories to score against.
    private func computeHealthScore(from summaries: [GetBudgetSummaryUseCase.Output]) -> Int? {
        let budgeted = summaries.reduce(Decimal(0)) { $0 + $1.budget.amount }
        guard budgeted > 0 else { return nil }
        let spent = summaries.reduce(Decimal(0)) { $0 + $1.spent }
        let remaining = budgeted > spent ? budgeted - spent : Decimal(0)
        let ratio = NSDecimalNumber(decimal: remaining / budgeted).doubleValue
        return Int((ratio * 100).rounded())
    }

    @MainActor
    private func loadTreeRingData() throws {
        let calendar = Calendar.current
        let now = Date()
        guard let monthInterval = calendar.dateInterval(of: .month, for: now) else { return }
        let interval = DateInterval(start: monthInterval.start, end: now)

        let spending = try getSpendingByCategoryUseCase.execute(
            .init(interval: interval, includeSubcategories: false)
        )

        let total = spending.reduce(Decimal(0)) { $0 + $1.amount }
        totalSpendFormatted = NSDecimalNumber(decimal: total).doubleValue
            .formatted(.currency(code: "USD").precision(.fractionLength(0)))

        treeRingSlices = TreeRingChart.makeSlices(from: spending)
    }
}

// MARK: - Preview support

extension BudgetsViewModel {
    static var preview: BudgetsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = BudgetsViewModel(container: container)

        let now = Date()
        vm.categoryRows = [
            CategoryBudgetRow(
                id: UUID(),
                category: Category(id: UUID(), createdAt: now, name: "Housing & Utilities",
                                   color: "#173124", icon: "house", parentCategoryId: nil, isSystem: false, kind: .expense),
                summary: CategorySpendSummary(spent: 1200, budgeted: 1500)
            ),
            CategoryBudgetRow(
                id: UUID(),
                category: Category(id: UUID(), createdAt: now, name: "Food & Dining",
                                   color: "#77574d", icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense),
                summary: CategorySpendSummary(spent: 930, budgeted: 800)
            ),
        ]
        vm.treeRingSlices = [
            TreeRingSlice(label: "Housing", value: 1200, color: .appPrimary),
            TreeRingSlice(label: "Food",    value: 930,  color: .appSecondary),
        ]
        vm.totalSpendFormatted = "$2,130"
        vm.healthScore = 74
        return vm
    }
}

import SwiftUI

// MARK: - CategoryBudgetRow
// Pairs a Category with its current-period spend summary. Identifiable by category id.

struct CategoryBudgetRow: Identifiable {
    let id: UUID
    let category: Category
    let summary: CategorySpendSummary
}

// MARK: - CategoriesViewModel
// Owns use cases for categories, budget summaries, and spending-by-category for the TreeRingChart.

@Observable
final class CategoriesViewModel {

    // MARK: - State

    var categoryRows: [CategoryBudgetRow] = []
    var treeRingSlices: [TreeRingSlice] = []
    var totalSpendFormatted: String = "$0"
    /// 0–100 composite budget health. Nil when no budgeted categories exist yet.
    var healthScore: Int? = nil
    /// Month-over-month spend change. Nil until historical comparison data is available (Phase 5).
    var growthIndex: Double? = nil
    /// How many of the built-in default categories are currently absent. Drives
    /// the "Restore Defaults" affordance — shown only when > 0.
    var missingSystemCount: Int = 0
    var isLoading = false
    var errorMessage: String? = nil

    // MARK: - Use Cases

    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getAllBudgetSummariesUseCase: GetAllBudgetSummariesUseCase
    private let getSpendingByCategoryUseCase: GetSpendingByCategoryUseCase
    private let deleteCategoryUseCase: DeleteCategoryUseCase
    private let restoreSystemCategoriesUseCase: RestoreSystemCategoriesUseCase
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getCategoriesUseCase = container.getCategories
        self.getAllBudgetSummariesUseCase = container.getAllBudgetSummaries
        self.getSpendingByCategoryUseCase = container.getSpendingByCategory
        self.deleteCategoryUseCase = container.deleteCategory
        self.restoreSystemCategoriesUseCase = container.restoreSystemCategories
    }

    // MARK: - Edit / Delete

    func makeEditViewModel(for category: Category) -> NewCategoryViewModel {
        NewCategoryViewModel(container: container, editing: category)
    }

    @MainActor
    func deleteCategory(_ id: UUID) {
        do {
            try deleteCategoryUseCase.execute(.init(id: id, reassignTo: nil))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Restore defaults

    @MainActor
    func restoreDefaults() {
        do {
            try restoreSystemCategoriesUseCase.execute()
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
            try loadCategoryRows()
            try loadTreeRingData()
            missingSystemCount = try restoreSystemCategoriesUseCase.missingCount()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Private helpers

    @MainActor
    private func loadCategoryRows() throws {
        let categories = try getCategoriesUseCase.execute(.init(includeSystem: true, parentId: nil))

        // Budget summaries only exist for categories that have a budget record.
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

    // Scores 0–100: how much of the total budget remains unspent.
    // Returns nil when there are no budgeted categories to score against.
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

        let colors = TreeRingChart.defaultColors(for: spending.count)
        treeRingSlices = zip(spending, colors).map { item, color in
            TreeRingSlice(
                label: item.category.name,
                value: NSDecimalNumber(decimal: item.amount).doubleValue,
                color: color
            )
        }
    }
}

// MARK: - Preview support

extension CategoriesViewModel {
    static var preview: CategoriesViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = CategoriesViewModel(container: container)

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
            CategoryBudgetRow(
                id: UUID(),
                category: Category(id: UUID(), createdAt: now, name: "Wellness & Care",
                                   color: "#1f3025", icon: "heart", parentCategoryId: nil, isSystem: false, kind: .expense),
                summary: CategorySpendSummary(spent: 310, budgeted: 400)
            ),
            CategoryBudgetRow(
                id: UUID(),
                category: Category(id: UUID(), createdAt: now, name: "Transportation",
                                   color: "#173124", icon: "car", parentCategoryId: nil, isSystem: false, kind: .expense),
                summary: CategorySpendSummary(spent: 450, budgeted: 600)
            ),
        ]
        vm.treeRingSlices = [
            TreeRingSlice(label: "Housing",    value: 1200, color: .appPrimary),
            TreeRingSlice(label: "Food",       value: 930,  color: .appSecondary),
            TreeRingSlice(label: "Wellness",   value: 310,  color: .appTertiary),
            TreeRingSlice(label: "Transport",  value: 450,  color: .appPrimaryFixed),
        ]
        vm.totalSpendFormatted = "$2,890"
        vm.healthScore = 74
        vm.missingSystemCount = 3
        // growthIndex left nil — requires historical data (Phase 5)
        return vm
    }
}

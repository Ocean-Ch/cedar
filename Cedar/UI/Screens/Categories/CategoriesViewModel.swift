import SwiftUI

// MARK: - CategoryBudgetRow
// Used by the Budgets tab — kept here because BudgetsView already imports
// the existing CategoryCard surface that pairs a Category with a spend
// summary. The Categories tab itself no longer reads it.

struct CategoryBudgetRow: Identifiable {
    let id: UUID
    let category: Category
    let summary: CategorySpendSummary
}

// MARK: - CategoriesViewModel
// Pure taxonomy view model: list of categories with their identity (name,
// color, icon, kind) plus filter and edit/delete affordances. Budget data
// lives on BudgetsViewModel now.

@Observable
final class CategoriesViewModel {

    // MARK: - State

    var categories: [Category] = []
    /// Filter pill state. `nil` = show all kinds.
    var kindFilter: CategoryKind? = nil
    /// How many of the built-in default categories are currently absent. Drives
    /// the "Restore Defaults" affordance — shown only when > 0.
    var missingSystemCount: Int = 0
    /// Top expense categories for the current month, descending by amount.
    /// Drives the "Where Money Goes" distribution panel.
    var topExpenseDistribution: [TopCategorySpend] = []
    /// Top income categories for the current month, descending by amount.
    /// Drives the "Where Money Comes From" distribution panel.
    var topIncomeDistribution: [TopCategorySpend] = []
    /// Pre-formatted month totals shown next to each panel header.
    var expenseTotalFormatted: String = "$0"
    var incomeTotalFormatted: String = "$0"
    var isLoading = false
    var errorMessage: String? = nil

    private let distributionLimit = 5

    var filteredCategories: [Category] {
        guard let kind = kindFilter else { return categories }
        return categories.filter { $0.kind == kind }
    }

    // MARK: - Use Cases

    private let getCategoriesUseCase: GetCategoriesUseCase
    private let deleteCategoryUseCase: DeleteCategoryUseCase
    private let restoreSystemCategoriesUseCase: RestoreSystemCategoriesUseCase
    private let getSpendingByCategoryUseCase: GetSpendingByCategoryUseCase
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getCategoriesUseCase = container.getCategories
        self.deleteCategoryUseCase = container.deleteCategory
        self.restoreSystemCategoriesUseCase = container.restoreSystemCategories
        self.getSpendingByCategoryUseCase = container.getSpendingByCategory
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
            categories = try getCategoriesUseCase.execute(.init(includeSystem: true, parentId: nil))
            missingSystemCount = try restoreSystemCategoriesUseCase.missingCount()
            try loadDistributions()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    @MainActor
    private func loadDistributions() throws {
        let calendar = Calendar.current
        let now = Date()
        guard let monthInterval = calendar.dateInterval(of: .month, for: now) else { return }
        let interval = DateInterval(start: monthInterval.start, end: now)

        let expenses = try getSpendingByCategoryUseCase.execute(
            .init(interval: interval, includeSubcategories: false, kind: .expense)
        )
        let incomes = try getSpendingByCategoryUseCase.execute(
            .init(interval: interval, includeSubcategories: false, kind: .income)
        )

        topExpenseDistribution = makeTopItems(from: expenses)
        topIncomeDistribution = makeTopItems(from: incomes)

        let fmt: (Decimal) -> String = { decimal in
            NSDecimalNumber(decimal: decimal).doubleValue
                .formatted(.currency(code: "USD").precision(.fractionLength(0)))
        }
        expenseTotalFormatted = fmt(expenses.reduce(Decimal(0)) { $0 + $1.amount })
        incomeTotalFormatted = fmt(incomes.reduce(Decimal(0)) { $0 + $1.amount })
    }

    /// Slices spending into the top `distributionLimit` rows and assigns the
    /// themed palette so both panels render in the same colour vocabulary as
    /// the dashboard.
    private func makeTopItems(
        from spending: [GetSpendingByCategoryUseCase.CategorySpending]
    ) -> [TopCategorySpend] {
        let top = Array(spending.prefix(distributionLimit))
        let topTotal = top.reduce(Decimal(0)) { $0 + $1.amount }
        let colors = TreeRingChart.defaultColors(for: top.count)
        return zip(top, colors).map { item, color in
            let amount = NSDecimalNumber(decimal: item.amount).doubleValue
            let share: Double
            if topTotal > 0 {
                share = NSDecimalNumber(decimal: item.amount / topTotal).doubleValue
            } else {
                share = 0
            }
            return TopCategorySpend(
                id: item.category.id,
                name: item.category.name,
                icon: item.category.icon,
                color: color,
                amount: amount,
                share: share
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
        vm.categories = [
            Category(id: UUID(), createdAt: now, name: "Housing & Utilities",
                     color: "#173124", icon: "house", parentCategoryId: nil, isSystem: false, kind: .expense),
            Category(id: UUID(), createdAt: now, name: "Food & Dining",
                     color: "#77574d", icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense),
            Category(id: UUID(), createdAt: now, name: "Salary",
                     color: "#1f3025", icon: "banknote", parentCategoryId: nil, isSystem: true, kind: .income),
        ]
        vm.missingSystemCount = 3
        return vm
    }
}

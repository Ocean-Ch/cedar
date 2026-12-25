import SwiftUI

// MARK: - BudgetsViewModel
// Owns the data behind the Budgets tab: the Allocation Ledger (only the
// categories that actually have a budget), the budget hero (rings + pace),
// and the shared utilization summary. Mirrors the dashboard's "Budget Health"
// card so a category that is not yet budgeted does not appear here — see
// `categoryRows` for the contract.

@Observable
final class BudgetsViewModel {

    // MARK: - State

    /// Only categories with a live budget. An unbudgeted category is hidden
    /// from the Allocation Ledger until the user assigns a limit.
    var categoryRows: [CategoryBudgetRow] = []
    /// Utilization slices (spent / budgeted, 0…1+) used by the hero rings.
    /// Empty when no budgets exist — the view falls back to the empty state.
    var treeRingSlices: [TreeRingSlice] = []
    /// Headline shown inside the hero rings — overall consumption (e.g. "73%").
    var overallUtilizationFormatted: String = "0%"
    /// Caption next to the hero — absolute totals (e.g. "$3,210 of $4,500").
    var totalBudgetCaption: String = ""
    /// Spending pace vs. month progress, in signed percentage points.
    /// +12 = spent 12pp more than the month elapsed; -8 = spent 8pp less.
    /// Nil when no budgeted categories exist yet.
    var paceDelta: Int? = nil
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

    /// Single source of truth for the Budgets tab. Only categories with a
    /// budget appear in the ledger; the hero rings show utilization (not
    /// distribution) so the visual matches the dashboard "Budget Health" card.
    @MainActor
    private func loadBudgetState() throws {
        let summaries = try getAllBudgetSummariesUseCase.execute(.init(asOf: Date()))
        hasBudgets = !summaries.isEmpty

        // Pull every expense category so we can resolve names/icons on the
        // budgeted rows without round-tripping per row.
        let allCategories = try getCategoriesUseCase.execute(
            .init(includeSystem: true, parentId: nil, kind: .expense)
        )
        let categoryById = Dictionary(uniqueKeysWithValues: allCategories.map { ($0.id, $0) })

        // Build ledger rows from summaries (not from all categories), so
        // unbudgeted categories never surface as $0/$0 placeholders.
        categoryRows = summaries.compactMap { summary in
            guard let category = categoryById[summary.budget.categoryId] else { return nil }
            return CategoryBudgetRow(
                id: category.id,
                category: category,
                summary: CategorySpendSummary(
                    spent: NSDecimalNumber(decimal: summary.spent).doubleValue,
                    budgeted: NSDecimalNumber(decimal: summary.budget.amount).doubleValue,
                    nearAt: NSDecimalNumber(decimal: summary.budget.alertThreshold).doubleValue
                ),
                budget: summary.budget
            )
        }
        .sorted { lhs, rhs in
            // Most-burdened budgets first — the eye lands on overspend.
            lhs.summary.utilization > rhs.summary.utilization
        }

        // Hero ring data
        treeRingSlices = TreeRingChart.makeUtilizationSlices(
            from: summaries,
            nameResolver: { id in categoryById[id]?.name ?? "Uncategorized" }
        )

        let totalBudget = summaries.reduce(Decimal(0)) { $0 + $1.budget.amount }
        let totalSpent = summaries.reduce(Decimal(0)) { $0 + $1.spent }
        let budgetDbl = NSDecimalNumber(decimal: totalBudget).doubleValue
        let spentDbl = NSDecimalNumber(decimal: totalSpent).doubleValue
        if budgetDbl > 0 {
            let pct = Int(((spentDbl / budgetDbl) * 100).rounded())
            overallUtilizationFormatted = "\(pct)%"
            let fmt: (Double) -> String = { $0.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0))) }
            totalBudgetCaption = "\(fmt(spentDbl)) of \(fmt(budgetDbl))"
        } else {
            overallUtilizationFormatted = "0%"
            totalBudgetCaption = ""
        }

        paceDelta = computePaceDelta(spent: spentDbl, budgeted: budgetDbl, asOf: Date())
    }

    /// Signed pp delta between actual utilization and month-elapsed ratio.
    /// Positive = ahead of plan (overspending pace); negative = under pace.
    /// Returns nil when nothing is budgeted yet.
    private func computePaceDelta(spent: Double, budgeted: Double, asOf date: Date) -> Int? {
        guard budgeted > 0 else { return nil }
        let calendar = Calendar.current
        let day = calendar.component(.day, from: date)
        guard let range = calendar.range(of: .day, in: .month, for: date) else { return nil }
        let expected = Double(day) / Double(range.count)
        let actual = spent / budgeted
        return Int(((actual - expected) * 100).rounded())
    }
}

// MARK: - Preview support

extension BudgetsViewModel {
    static var preview: BudgetsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = BudgetsViewModel(container: container)

        let now = Date()
        vm.hasBudgets = true
        let housingId = UUID()
        let foodId = UUID()
        vm.categoryRows = [
            CategoryBudgetRow(
                id: housingId,
                category: Category(id: housingId, createdAt: now, name: "Housing & Utilities",
                                   color: "#173124", icon: "house", parentCategoryId: nil, isSystem: false, kind: .expense),
                summary: CategorySpendSummary(spent: 1200, budgeted: 1500),
                budget: Budget(id: UUID(), createdAt: now, categoryId: housingId, amount: 1500,
                               period: .monthly, startDate: now, endDate: nil, rollover: false, alertThreshold: 0.9)
            ),
            CategoryBudgetRow(
                id: foodId,
                category: Category(id: foodId, createdAt: now, name: "Food & Dining",
                                   color: "#77574d", icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense),
                summary: CategorySpendSummary(spent: 930, budgeted: 800),
                budget: Budget(id: UUID(), createdAt: now, categoryId: foodId, amount: 800,
                               period: .monthly, startDate: now, endDate: nil, rollover: false, alertThreshold: 0.9)
            ),
        ]
        vm.treeRingSlices = [
            TreeRingSlice(label: "Food",    value: 1.16, color: .appError),
            TreeRingSlice(label: "Housing", value: 0.80, color: .appPrimary),
        ]
        vm.overallUtilizationFormatted = "92%"
        vm.totalBudgetCaption = "$2,130 of $2,300"
        vm.paceDelta = 14
        return vm
    }
}

import SwiftUI

// MARK: - CategorySpendMetric
// Per-category month-to-date spend with a same-period comparison against last
// month, used to label each card on the Categories tab.

struct CategorySpendMetric {
    /// Current month-to-date total (absolute, in account currency).
    let currentAmount: Double
    /// Same-day-range total from the previous month.
    let previousAmount: Double
    /// The month compared against, short ("Oct") — a bare "+12%" on a card
    /// never said what it was relative to.
    var comparedTo: String = ""

    /// Fractional change vs. last month. `nil` when last month had no spend
    /// (any positive amount this month would be infinite growth — show "new"
    /// rather than a misleading percentage).
    var percentChange: Double? {
        guard previousAmount > 0 else { return nil }
        return (currentAmount - previousAmount) / previousAmount
    }

    var amountFormatted: String {
        currentAmount.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0)))
    }

    /// "+12% vs Oct" / "−5% vs Oct" / "Same as Oct" / "New" / "—". Sign uses
    /// the typographic minus.
    var changeFormatted: String {
        if currentAmount == 0 && previousAmount == 0 { return "—" }
        guard let change = percentChange else {
            return currentAmount > 0 ? "New" : "—"
        }
        let pct = Int((change * 100).rounded())
        let suffix = comparedTo.isEmpty ? "" : " vs \(comparedTo)"
        if pct == 0 { return comparedTo.isEmpty ? "0%" : "Same as \(comparedTo)" }
        return (pct > 0 ? "+\(pct)%" : "−\(abs(pct))%") + suffix
    }

    /// `true` when this month spent more than the same period last month.
    /// Used to colour the trend label.
    var isIncrease: Bool {
        guard let change = percentChange else { return false }
        return change > 0
    }
}

// MARK: - CategorySortOption
// User-selectable ordering for the Categories grid. Default is `.highestSpend`
// so the cards mirror the distribution panel's ranking.

enum CategorySortOption: String, CaseIterable, Identifiable {
    case highestSpend
    case biggestIncrease
    case nameAsc

    var id: String { rawValue }

    var label: String {
        switch self {
        case .highestSpend: return "Highest spend"
        case .biggestIncrease: return "Biggest increase"
        case .nameAsc: return "Name (A–Z)"
        }
    }
}

// MARK: - CategoriesViewModel
// Categories with their identity (name, color, icon, kind), what each came to
// in the selected month, and filter and edit/delete affordances. Backs the
// Mac's Categories screen and the phone's Spending tab; `budgetOverview` is
// for the latter, which shows limits beside the amounts. On the Mac budgets
// have their own screen (BudgetsViewModel).

@Observable
final class CategoriesViewModel {

    // MARK: - State

    var categories: [Category] = []
    /// Flat tag vocabulary, name-sorted, shown in the Tags section below the
    /// grid. Tags cut across categories, so they're unaffected by the kind
    /// filter and sort controls.
    var tags: [Tag] = []
    /// Filter pill state. `nil` = show all kinds.
    var kindFilter: CategoryKind? = nil
    /// Card ordering. Defaults to highest-spend so the grid leads with the
    /// categories that are pulling the most weight this month.
    var sortOption: CategorySortOption = .highestSpend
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
    /// The same totals as parts, for a display-size figure.
    var expenseTotalParts: [MoneyFormat.MoneyParts] = []
    var incomeTotalParts: [MoneyFormat.MoneyParts] = []
    /// How the selected month sits against the budgets that applied to it.
    var budgetOverview: BudgetOverview = .empty
    /// Whether any budget exists at all, including ones too new for the
    /// month on screen.
    var hasBudgets = false
    /// Start-of-month anchor for the period currently on screen. Defaults to the
    /// current month; the header's `MonthNavigator` moves it. All distribution
    /// queries derive their window from this.
    var selectedMonth: Date = MonthWindow.startOfMonth(Date())
    /// Start-of-month of the user's earliest transaction — the floor the month
    /// navigator can't step below. Recomputed on each `load()`.
    var earliestDataMonth: Date = MonthWindow.startOfMonth(Date())
    /// Per-category MTD spend + same-period MoM comparison. Keyed by category
    /// id. Missing entries indicate no activity in either month.
    var categorySpend: [UUID: CategorySpendMetric] = [:]
    var isLoading = false
    var errorMessage: String? = nil

    private let distributionLimit = 5

    var filteredCategories: [Category] {
        let base: [Category]
        if let kind = kindFilter {
            base = categories.filter { $0.kind == kind }
        } else {
            base = categories
        }
        return base.sorted(by: sortPredicate)
    }

    private func sortPredicate(_ a: Category, _ b: Category) -> Bool {
        switch sortOption {
        case .highestSpend:
            let aAmt = categorySpend[a.id]?.currentAmount ?? 0
            let bAmt = categorySpend[b.id]?.currentAmount ?? 0
            if aAmt != bAmt { return aAmt > bAmt }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        case .biggestIncrease:
            // Categories with no comparable history sort last; among those that
            // do, larger positive % change comes first. Negative changes (a
            // decrease) sort below positive ones but above no-history.
            let aChange = categorySpend[a.id]?.percentChange
            let bChange = categorySpend[b.id]?.percentChange
            switch (aChange, bChange) {
            case let (l?, r?): return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        case .nameAsc:
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // MARK: - Use Cases

    private let getCategoriesUseCase: GetCategoriesUseCase
    private let deleteCategoryUseCase: DeleteCategoryUseCase
    private let restoreSystemCategoriesUseCase: RestoreSystemCategoriesUseCase
    private let getSpendingByCategoryUseCase: GetSpendingByCategoryUseCase
    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getAllBudgetSummariesUseCase: GetAllBudgetSummariesUseCase
    private let getTagsUseCase: GetTagsUseCase
    private let createTagUseCase: CreateTagUseCase
    private let updateTagUseCase: UpdateTagUseCase
    private let deleteTagUseCase: DeleteTagUseCase
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getCategoriesUseCase = container.getCategories
        self.deleteCategoryUseCase = container.deleteCategory
        self.restoreSystemCategoriesUseCase = container.restoreSystemCategories
        self.getSpendingByCategoryUseCase = container.getSpendingByCategory
        self.getTransactionsUseCase = container.getTransactions
        self.getAllBudgetSummariesUseCase = container.getAllBudgetSummaries
        self.getTagsUseCase = container.getTags
        self.createTagUseCase = container.createTag
        self.updateTagUseCase = container.updateTag
        self.deleteTagUseCase = container.deleteTag
    }

    // MARK: - Month navigation

    /// Start-of-month for "now" — the newest month the navigator can reach (no
    /// browsing into the future).
    private var currentMonth: Date { MonthWindow.startOfMonth(Date()) }

    var canGoPrevious: Bool {
        MonthWindow.canStepBack(from: selectedMonth, earliest: earliestDataMonth)
    }
    var canGoNext: Bool {
        MonthWindow.canStepForward(from: selectedMonth, latest: currentMonth)
    }

    /// Long label for the header, e.g. "July 2026".
    var monthLabel: String {
        selectedMonth.formatted(.dateTime.month(.wide).year())
    }

    /// Label for the distribution-panel totals. "This Month" while viewing the
    /// current month; otherwise the month name ("Jun 2026") so a past period is
    /// never mislabeled as the present.
    var periodTotalLabel: String {
        Calendar.current.isDate(selectedMonth, equalTo: Date(), toGranularity: .month)
            ? "This Month"
            : selectedMonth.formatted(.dateTime.month(.abbreviated).year())
    }

    /// Jump-menu entries, newest first, from the earliest data month to now.
    var availableMonths: [MonthNavigatorOption] {
        MonthWindow.monthAnchors(earliest: earliestDataMonth, latest: currentMonth).map {
            MonthNavigatorOption(id: $0, label: $0.formatted(.dateTime.month(.wide).year()))
        }
    }

    /// The month the cards compare against, e.g. "Oct".
    var previousMonthShortLabel: String {
        MonthWindow.step(selectedMonth, by: -1).formatted(.dateTime.month(.abbreviated))
    }

    @MainActor func goPreviousMonth() { selectMonth(MonthWindow.step(selectedMonth, by: -1)) }
    @MainActor func goNextMonth() { selectMonth(MonthWindow.step(selectedMonth, by: 1)) }

    /// Move to `date`'s month (clamped into the valid range) and reload.
    @MainActor
    func selectMonth(_ date: Date) {
        selectedMonth = MonthWindow.clamp(date, earliest: earliestDataMonth, latest: currentMonth)
        load()
    }

    // MARK: - Edit / Delete

    func makeEditViewModel(for category: Category) -> NewCategoryViewModel {
        NewCategoryViewModel(container: container, editing: category)
    }

    /// The budget form for a category: its budget when it has one, else new.
    func makeBudgetViewModel(for category: Category) -> NewBudgetViewModel {
        if let entry = budgetOverview.entries.first(where: { $0.budget.categoryId == category.id }) {
            return NewBudgetViewModel(container: container, editing: entry.budget)
        }
        return NewBudgetViewModel(container: container, for: category.id)
    }

    /// The Rules sheet opened from the grid controls row — rules are
    /// categorization taxonomy, so they live off this screen.
    func makeRulesViewModel() -> RulesViewModel {
        RulesViewModel(container: container)
    }

    /// The drill-in sheet listing one category's transactions, opened by
    /// tapping a grid card — on the month the screen is showing, so the list
    /// adds up to the figure on the card.
    func makeCategoryTransactionsViewModel(for category: Category) -> CategoryTransactionsViewModel {
        CategoryTransactionsViewModel(
            container: container,
            category: category,
            period: Calendar.current.dateInterval(of: .month, for: selectedMonth),
            periodLabel: monthLabel
        )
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

    // MARK: - Tags

    @MainActor
    func createTag(name: String) {
        do {
            _ = try createTagUseCase.execute(.init(name: name))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    func renameTag(_ id: UUID, to name: String) {
        do {
            _ = try updateTagUseCase.execute(.init(id: id, name: name))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    func deleteTag(_ id: UUID) {
        do {
            try deleteTagUseCase.execute(.init(id: id))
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
            tags = try getTagsUseCase.execute()
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            missingSystemCount = try restoreSystemCategoriesUseCase.missingCount()
            try refreshMonthBounds()
            try loadDistributions()
            try loadBudgets()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Recompute the earliest browsable month from the ledger and keep the
    /// selected month inside `[earliest, current]` (e.g. if the user deleted the
    /// transactions that anchored an older month).
    @MainActor
    private func refreshMonthBounds() throws {
        let all = try getTransactionsUseCase.execute(filter: TransactionFilter())
        if let earliest = all.map(\.date).min() {
            earliestDataMonth = MonthWindow.startOfMonth(earliest)
        } else {
            earliestDataMonth = currentMonth
        }
        selectedMonth = MonthWindow.clamp(selectedMonth, earliest: earliestDataMonth, latest: currentMonth)
    }

    @MainActor
    private func loadBudgets() throws {
        let asOf = BudgetOverview.reference(forMonthContaining: selectedMonth)
        let summaries = try getAllBudgetSummariesUseCase.execute(.init(asOf: asOf))
        hasBudgets = !summaries.isEmpty
        budgetOverview = BudgetOverview(summaries: summaries, asOf: asOf)
    }

    @MainActor
    private func loadDistributions() throws {
        let calendar = Calendar.current
        let interval = MonthWindow.interval(forMonthContaining: selectedMonth)

        // Same-day-range comparison: e.g. on the 14th, compare days 1–14 of
        // this month against days 1–14 of last month. Apples-to-apples even
        // partway through the month.
        let previousInterval = previousPeriodInterval(matching: interval, calendar: calendar)

        let expenses = try getSpendingByCategoryUseCase.execute(
            .init(interval: interval, includeSubcategories: false, kind: .expense)
        )
        let incomes = try getSpendingByCategoryUseCase.execute(
            .init(interval: interval, includeSubcategories: false, kind: .income)
        )
        let previousExpenses: [GetSpendingByCategoryUseCase.CategorySpending]
        let previousIncomes: [GetSpendingByCategoryUseCase.CategorySpending]
        if let previousInterval {
            previousExpenses = try getSpendingByCategoryUseCase.execute(
                .init(interval: previousInterval, includeSubcategories: false, kind: .expense)
            )
            previousIncomes = try getSpendingByCategoryUseCase.execute(
                .init(interval: previousInterval, includeSubcategories: false, kind: .income)
            )
        } else {
            previousExpenses = []
            previousIncomes = []
        }

        topExpenseDistribution = makeTopItems(from: expenses)
        topIncomeDistribution = makeTopItems(from: incomes)
        categorySpend = makeSpendMetrics(
            current: expenses + incomes,
            previous: previousExpenses + previousIncomes
        )

        // Roll up the per-currency composition so the totals convert (or break
        // out per currency) rather than summing mixed currencies as one unit.
        let expenseTotal = expenses.reduce(into: MoneyBreakdown()) { $0.add($1.breakdown) }
        let incomeTotal = incomes.reduce(into: MoneyBreakdown()) { $0.add($1.breakdown) }
        expenseTotalFormatted = MoneyFormat.aggregate(expenseTotal)
        incomeTotalFormatted = MoneyFormat.aggregate(incomeTotal)
        expenseTotalParts = MoneyFormat.aggregateParts(expenseTotal)
        incomeTotalParts = MoneyFormat.aggregateParts(incomeTotal)
    }

    /// Build the equivalent date range one month earlier. Clamps the end day
    /// to the previous month's length (e.g. comparing March 31 → MTD March
    /// uses February 28 as its endpoint).
    private func previousPeriodInterval(
        matching interval: DateInterval,
        calendar: Calendar
    ) -> DateInterval? {
        guard let prevStart = calendar.date(byAdding: .month, value: -1, to: interval.start),
              let prevMonth = calendar.dateInterval(of: .month, for: prevStart) else {
            return nil
        }
        let elapsed = interval.end.timeIntervalSince(interval.start)
        let cappedEnd = min(prevMonth.start.addingTimeInterval(elapsed), prevMonth.end)
        return DateInterval(start: prevMonth.start, end: cappedEnd)
    }

    /// Collapse the per-kind spending arrays into a single `[id: metric]` map.
    /// A category appears here only when it had activity in at least one of
    /// the two windows.
    private func makeSpendMetrics(
        current: [GetSpendingByCategoryUseCase.CategorySpending],
        previous: [GetSpendingByCategoryUseCase.CategorySpending]
    ) -> [UUID: CategorySpendMetric] {
        var currentTotals: [UUID: Double] = [:]
        for row in current {
            currentTotals[row.category.id, default: 0] += NSDecimalNumber(decimal: row.amount).doubleValue
        }
        var previousTotals: [UUID: Double] = [:]
        for row in previous {
            previousTotals[row.category.id, default: 0] += NSDecimalNumber(decimal: row.amount).doubleValue
        }
        var out: [UUID: CategorySpendMetric] = [:]
        for id in Set(currentTotals.keys).union(previousTotals.keys) {
            out[id] = CategorySpendMetric(
                currentAmount: currentTotals[id] ?? 0,
                previousAmount: previousTotals[id] ?? 0,
                comparedTo: previousMonthShortLabel
            )
        }
        return out
    }

    /// Slices spending into the top `distributionLimit` rows and assigns the
    /// themed palette so both panels render in the same colour vocabulary as
    /// the dashboard.
    private func makeTopItems(
        from spending: [GetSpendingByCategoryUseCase.CategorySpending]
    ) -> [TopCategorySpend] {
        TopCategorySpend.rows(from: Array(spending.prefix(distributionLimit)))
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
        vm.tags = [
            Tag(id: UUID(), createdAt: now, name: "japan trip"),
            Tag(id: UUID(), createdAt: now, name: "reimbursable"),
        ]
        return vm
    }
}

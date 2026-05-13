import SwiftUI

// MARK: - TopCategorySpend
// Compact summary for the Dashboard "Top Categories" card. Carries the resolved
// SwiftUI color so the view layer doesn't re-parse `Category.color` strings.

struct TopCategorySpend: Identifiable {
    let id: UUID
    let name: String
    let icon: String
    let color: Color
    let amount: Double
    /// share of the spending shown in the card (0…1).
    let share: Double

    var amountFormatted: String {
        amount.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }

    var sharePercent: Int { Int((share * 100).rounded()) }
}

// MARK: - BudgetUtilizationRow
// Row data for the dashboard "Budget Health" card legend. One per budgeted
// category, ordered by descending utilization.

struct BudgetUtilizationRow: Identifiable {
    let id: UUID
    let name: String
    let color: Color
    let spent: Double
    let budgeted: Double
    let utilization: Double
    let isOverBudget: Bool

    var spentFormatted: String {
        spent.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }
    var budgetedFormatted: String {
        budgeted.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }
    var utilizationPercent: Int { Int((utilization * 100).rounded()) }
}

// MARK: - DashboardViewModel
// Owns the use cases for aggregate net worth, recent transactions,
// and category spending (Budget Health ring + Spending tab bar chart).

@Observable
final class DashboardViewModel {

    // MARK: - State

    var netWorth: Decimal = 0
    var netWorthDelta: String = ""
    var isDeltaPositive: Bool = true
    var recentTransactions: [Transaction] = []
    var categoryMap: [UUID: Category] = [:]
    /// Distribution slices for screens that read "where money goes." Retained
    /// on the view model in case future surfaces need it; the dashboard's own
    /// Budget Health card now uses `budgetUtilizationSlices` instead.
    var categorySlices: [TreeRingSlice] = []
    /// Per-category utilization (spent / budgeted) for the dashboard "Budget
    /// Health" ring. Empty when the user hasn't created any budgets.
    var budgetUtilizationSlices: [TreeRingSlice] = []
    /// Headline shown inside the rings — overall budget consumption, e.g. "73%".
    var overallUtilizationFormatted: String = "0%"
    /// Caption above the ring with absolute totals, e.g. "$3,210 of $4,500".
    var totalBudgetCaption: String = ""
    /// Top-3 budget summaries (highest utilization), used for the legend rows
    /// under the dashboard ring.
    var topBudgetRows: [BudgetUtilizationRow] = []
    /// True when the user has at least one budget — drives empty-state copy.
    var hasBudgets: Bool = false
    /// Top spending categories for the current month, descending by amount. Drives
    /// the Dashboard "Top Categories" card. Capped at `topCategoriesLimit`.
    var topCategories: [TopCategorySpend] = []
    var spendingTrajectory: [SpendingDataPoint] = []
    /// Net worth snapshots, one per day from `dataStartDate` to today. Derived
    /// from transactions — never extrapolated before the user's actual ledger
    /// begins.
    var netWorthHistory: [NetWorthDataPoint] = []
    /// First day on which the user had any data (earliest of account creation
    /// or first transaction). The chart clamps to this floor so range selectors
    /// can never request phantom pre-history.
    var dataStartDate: Date? = nil
    var isLoading = false
    var errorMessage: String? = nil

    private let topCategoriesLimit = 5

    var netWorthFormatted: String {
        let value = NSDecimalNumber(decimal: abs(netWorth)).doubleValue
        return value.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }

    var totalSpendFormatted: String {
        let total = categorySlices.reduce(0) { $0 + $1.value }
        return total.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }

    // MARK: - Use Cases

    private let getNetWorthUseCase: GetNetWorthUseCase
    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getSpendingByCategoryUseCase: GetSpendingByCategoryUseCase
    private let getSpendingOverTimeUseCase: GetSpendingOverTimeUseCase
    private let getAllBudgetSummariesUseCase: GetAllBudgetSummariesUseCase
    private let deleteTransactionUseCase: DeleteTransactionUseCase
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getNetWorthUseCase = container.getNetWorth
        self.getTransactionsUseCase = container.getTransactions
        self.getAccountsUseCase = container.getAccounts
        self.getCategoriesUseCase = container.getCategories
        self.getSpendingByCategoryUseCase = container.getSpendingByCategory
        self.getSpendingOverTimeUseCase = container.getSpendingOverTime
        self.getAllBudgetSummariesUseCase = container.getAllBudgetSummaries
        self.deleteTransactionUseCase = container.deleteTransaction
    }

    // MARK: - Edit / Delete

    func makeEditViewModel(for transaction: Transaction) -> NewTransactionViewModel {
        NewTransactionViewModel(container: container, editing: transaction)
    }

    @MainActor
    func deleteTransaction(_ id: UUID) {
        do {
            try deleteTransactionUseCase.execute(.init(id: id))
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
            try loadNetWorth()
            try loadRecentTransactions()
            try loadCategorySpending()
            try loadBudgetHealth()
            try loadSpendingTrajectory()
            try rebuildNetWorthHistory()
            computeMonthToDateDelta()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Private helpers

    @MainActor
    private func loadNetWorth() throws {
        let output = try getNetWorthUseCase.execute()
        netWorth = output.netWorth
    }

    /// MTD = (net worth today − net worth at end of prior month) ÷ prior baseline.
    /// Falls back to the earliest snapshot when the ledger started this month, so
    /// new users still get a meaningful number rather than a dash.
    @MainActor
    private func computeMonthToDateDelta() {
        let calendar = Calendar.current
        let now = Date()
        guard let monthInterval = calendar.dateInterval(of: .month, for: now) else {
            netWorthDelta = ""
            isDeltaPositive = true
            return
        }
        let monthStartDay = calendar.startOfDay(for: monthInterval.start)
        let history = netWorthHistory.sorted { $0.date < $1.date }

        let baseline = history.last(where: { $0.date < monthStartDay })?.amount
            ?? history.first?.amount
        let current = history.last?.amount
            ?? NSDecimalNumber(decimal: netWorth).doubleValue

        guard let baseline, abs(baseline) > 0.005 else {
            netWorthDelta = ""
            isDeltaPositive = true
            return
        }
        let pct = (current - baseline) / abs(baseline) * 100
        isDeltaPositive = pct >= 0
        let sign = pct >= 0 ? "+" : ""
        netWorthDelta = "\(sign)\(String(format: "%.1f", pct))%"
    }

    @MainActor
    private func loadRecentTransactions() throws {
        let all = try getTransactionsUseCase.execute(filter: TransactionFilter())
        recentTransactions = Array(all.prefix(5))
    }

    @MainActor
    private func loadCategorySpending() throws {
        let calendar = Calendar.current
        let now = Date()
        guard let monthInterval = calendar.dateInterval(of: .month, for: now) else { return }
        let interval = DateInterval(start: monthInterval.start, end: now)

        let spending = try getSpendingByCategoryUseCase.execute(
            .init(interval: interval, includeSubcategories: false)
        )
        categorySlices = TreeRingChart.makeSlices(from: spending)
        // Map needs *every* category so the Recent Activity rows can resolve
        // their icon — income categories and zero-spend expense categories
        // wouldn't appear in `spending`, which is filtered to the current
        // month's outflows.
        let allCategories = try getCategoriesUseCase.execute(
            .init(includeSystem: true, parentId: nil)
        )
        categoryMap = Dictionary(uniqueKeysWithValues: allCategories.map { ($0.id, $0) })

        let top = Array(spending.prefix(topCategoriesLimit))
        let topTotal = top.reduce(Decimal(0)) { $0 + $1.amount }
        let topColors = TreeRingChart.defaultColors(for: top.count)
        topCategories = zip(top, topColors).map { item, color in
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

    /// Pulls every budget summary, derives utilization slices for the dashboard
    /// ring, and builds the top-3 legend rows. Empty arrays + 0% headline when
    /// the user hasn't created any budgets yet.
    @MainActor
    private func loadBudgetHealth() throws {
        let summaries = try getAllBudgetSummariesUseCase.execute(.init(asOf: Date()))
        hasBudgets = !summaries.isEmpty

        guard !summaries.isEmpty else {
            budgetUtilizationSlices = []
            topBudgetRows = []
            overallUtilizationFormatted = "0%"
            totalBudgetCaption = ""
            return
        }

        let nameResolver: (UUID) -> String = { [categoryMap] id in
            categoryMap[id]?.name ?? "Uncategorized"
        }
        budgetUtilizationSlices = TreeRingChart.makeUtilizationSlices(
            from: summaries,
            nameResolver: nameResolver
        )

        // Overall consumption — informative when budgets cover different
        // amounts (a 50% category and a 90% category don't average to 70%).
        let totalBudget = summaries.reduce(Decimal(0)) { $0 + $1.budget.amount }
        let totalSpent = summaries.reduce(Decimal(0)) { $0 + $1.spent }
        let budgetDbl = NSDecimalNumber(decimal: totalBudget).doubleValue
        let spentDbl = NSDecimalNumber(decimal: totalSpent).doubleValue
        if budgetDbl > 0 {
            let pct = Int(((spentDbl / budgetDbl) * 100).rounded())
            overallUtilizationFormatted = "\(pct)%"
        } else {
            overallUtilizationFormatted = "0%"
        }
        let fmt: (Double) -> String = { $0.formatted(.currency(code: "USD").precision(.fractionLength(0))) }
        totalBudgetCaption = "\(fmt(spentDbl)) of \(fmt(budgetDbl))"

        // Legend mirrors the ring order — outer ring = most-burdened budget.
        let sorted = summaries.sorted { lhs, rhs in
            NSDecimalNumber(decimal: lhs.percentUsed).doubleValue >
            NSDecimalNumber(decimal: rhs.percentUsed).doubleValue
        }
        let colors = TreeRingChart.defaultColors(for: sorted.count)
        topBudgetRows = Array(zip(sorted, colors).prefix(3)).map { summary, color in
            let isOver = summary.isOverBudget
            return BudgetUtilizationRow(
                id: summary.budget.categoryId,
                name: nameResolver(summary.budget.categoryId),
                color: isOver ? .appError : color,
                spent: NSDecimalNumber(decimal: summary.spent).doubleValue,
                budgeted: NSDecimalNumber(decimal: summary.budget.amount).doubleValue,
                utilization: NSDecimalNumber(decimal: summary.percentUsed).doubleValue,
                isOverBudget: isOver
            )
        }
    }

    @MainActor
    private func loadSpendingTrajectory() throws {
        let calendar = Calendar.current
        let now = Date()
        let currentMonth = calendar.date(
            from: calendar.dateComponents([.year, .month], from: now)
        ) ?? now

        guard let startMonth = calendar.date(byAdding: .month, value: -6, to: currentMonth),
              let endOfCurrentMonth = calendar.date(byAdding: .month, value: 1, to: currentMonth)
        else {
            spendingTrajectory = []
            return
        }

        let output = try getSpendingOverTimeUseCase.execute(
            .init(
                interval: DateInterval(start: startMonth, end: endOfCurrentMonth),
                granularity: .monthly
            )
        )

        let outputByMonth = Dictionary(
            uniqueKeysWithValues: output.map { ($0.date, $0.amount) }
        )

        spendingTrajectory = (0...6).compactMap { offset in
            guard let monthDate = calendar.date(byAdding: .month, value: offset, to: startMonth)
            else {
                return nil
            }

            let amount = outputByMonth[monthDate] ?? 0
            return SpendingDataPoint(
                date: monthDate,
                amount: NSDecimalNumber(decimal: amount).doubleValue,
                // The in-progress current month is rendered as projected.
                isProjected: calendar.isDate(
                    monthDate,
                    equalTo: currentMonth,
                    toGranularity: .month
                )
            )
        }
    }

    /// Builds a truthful daily net-worth series by walking transactions forward
    /// from the pre-transaction balance (`currentNetWorth − Σ tx.amount`).
    ///
    /// History begins at the earliest of any account's `createdAt` or the first
    /// transaction date — never before. There is no synthesized "pre-history"
    /// stretch, so the chart can't show phantom $0 years on a 10-day-old ledger.
    @MainActor
    private func rebuildNetWorthHistory() throws {
        let allAccounts = try getAccountsUseCase.execute()
        let allTransactions = try getTransactionsUseCase.execute(filter: TransactionFilter())
        let sortedTransactions = allTransactions.sorted { $0.date < $1.date }

        let earliestAccount = allAccounts.map(\.createdAt).min()
        let earliestTransaction = sortedTransactions.first?.date
        let candidates = [earliestAccount, earliestTransaction].compactMap { $0 }
        guard let earliestRaw = candidates.min() else {
            netWorthHistory = []
            dataStartDate = nil
            return
        }

        let calendar = Calendar.current
        let now = Date()
        let startDay = calendar.startOfDay(for: earliestRaw)
        let endDay = calendar.startOfDay(for: now)

        let currentWorth = NSDecimalNumber(decimal: netWorth).doubleValue
        let totalChange = sortedTransactions.reduce(0.0) {
            $0 + NSDecimalNumber(decimal: $1.amount).doubleValue
        }
        var runningBalance = currentWorth - totalChange

        var points: [NetWorthDataPoint] = []
        var txIndex = 0
        var day = startDay
        while day <= endDay {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            while txIndex < sortedTransactions.count, sortedTransactions[txIndex].date < nextDay {
                runningBalance += NSDecimalNumber(decimal: sortedTransactions[txIndex].amount).doubleValue
                txIndex += 1
            }
            points.append(NetWorthDataPoint(date: day, amount: runningBalance))
            if nextDay == day { break }
            day = nextDay
        }

        // Snap the final point to the canonical current net worth — protects
        // against floating-point drift across many transactions.
        if let last = points.last, last.date == endDay {
            points[points.count - 1] = NetWorthDataPoint(date: last.date, amount: currentWorth)
        }

        netWorthHistory = points
        dataStartDate = points.first?.date
    }

}

// MARK: - Preview support

extension DashboardViewModel {
    static var preview: DashboardViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = DashboardViewModel(container: container)

        vm.netWorth = 1_428_590
        vm.netWorthDelta = "+4.2%"
        vm.isDeltaPositive = true

        let calendar = Calendar.current
        let now = Date()
        vm.recentTransactions = [
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: -124.50,
                date: calendar.date(byAdding: .day, value: -2, to: now)!,
                merchant: "Artisan Botany Supplies", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: -2410.00,
                date: calendar.date(byAdding: .day, value: -4, to: now)!,
                merchant: "Dividend Yield · Equity Fund", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: -1105.20,
                date: calendar.date(byAdding: .day, value: -7, to: now)!,
                merchant: "Cedarwood Property Tax", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
        ]
        vm.categorySlices = [
            TreeRingSlice(label: "Housing",       value: 1850, color: .indigo),
            TreeRingSlice(label: "Groceries",     value: 640,  color: .green),
            TreeRingSlice(label: "Dining Out",    value: 410,  color: .orange),
            TreeRingSlice(label: "Transport",     value: 280,  color: .blue),
            TreeRingSlice(label: "Entertainment", value: 175,  color: .purple),
        ]
        vm.topCategories = [
            TopCategorySpend(id: UUID(), name: "Housing",       icon: "house",       color: .indigo, amount: 1850, share: 0.54),
            TopCategorySpend(id: UUID(), name: "Groceries",     icon: "cart",        color: .green,  amount: 640,  share: 0.19),
            TopCategorySpend(id: UUID(), name: "Dining Out",    icon: "fork.knife",  color: .orange, amount: 410,  share: 0.12),
            TopCategorySpend(id: UUID(), name: "Transport",     icon: "car",         color: .blue,   amount: 280,  share: 0.08),
            TopCategorySpend(id: UUID(), name: "Entertainment", icon: "tv",          color: .purple, amount: 175,  share: 0.05),
        ]
        vm.spendingTrajectory = [
            SpendingDataPoint(
                date: calendar.date(byAdding: .month, value: -6, to: now)!,
                amount: 1800,
                isProjected: false
            ),
            SpendingDataPoint(
                date: calendar.date(byAdding: .month, value: -5, to: now)!,
                amount: 2200,
                isProjected: false
            ),
            SpendingDataPoint(
                date: calendar.date(byAdding: .month, value: -4, to: now)!,
                amount: 2100,
                isProjected: false
            ),
            SpendingDataPoint(
                date: calendar.date(byAdding: .month, value: -3, to: now)!,
                amount: 2500,
                isProjected: false
            ),
            SpendingDataPoint(
                date: calendar.date(byAdding: .month, value: -2, to: now)!,
                amount: 2700,
                isProjected: false
            ),
            SpendingDataPoint(
                date: calendar.date(byAdding: .month, value: -1, to: now)!,
                amount: 2400,
                isProjected: false
            ),
            SpendingDataPoint(
                date: calendar.date(byAdding: .month, value: 0, to: now)!,
                amount: 2900,
                isProjected: true
            ),
        ]
        // 10-day window — mirrors a freshly-seeded ledger (account created ~10
        // days ago, transactions added since). The chart should clamp here.
        let dailyAmounts: [Double] = [
            36_500, 36_780, 37_120, 37_900, 38_240,
            38_410, 39_050, 39_320, 39_700, 40_000,
        ]
        vm.netWorthHistory = dailyAmounts.enumerated().compactMap { offset, amount in
            let day = calendar.date(byAdding: .day, value: offset - (dailyAmounts.count - 1), to: now) ?? now
            return NetWorthDataPoint(
                date: calendar.startOfDay(for: day),
                amount: amount
            )
        }
        vm.dataStartDate = vm.netWorthHistory.first?.date
        return vm
    }
}

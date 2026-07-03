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
        amount.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0)))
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
        spent.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0)))
    }
    var budgetedFormatted: String {
        budgeted.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0)))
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
    /// Net worth composed per currency, for the per-currency inline breakdown.
    /// `netWorth` stays the convert-mode single figure; this drives display.
    var netWorthBreakdown = MoneyBreakdown()
    var netWorthDelta: String = ""
    var isDeltaPositive: Bool = true
    var recentTransactions: [Transaction] = []
    var categoryMap: [UUID: Category] = [:]
    /// Distribution slices for screens that read "where money goes." Retained
    /// on the view model in case future surfaces need it; the dashboard's own
    /// Budget Health card now uses `budgetUtilizationSlices` instead.
    var categorySlices: [TreeRingSlice] = []
    /// Per-currency composition of this month's total spend, for the
    /// per-currency inline breakdown on the total-spent figure.
    var spendingTotalBreakdown = MoneyBreakdown()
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

    /// Net worth contribution from assets and liabilities (assets − liabilities).
    /// Held constant across the net-worth history because these are point-in-time
    /// values with no recorded per-day history. Set by `loadNetWorth`.
    private var nonAccountNetWorth: Decimal = 0

    /// Net worth as per-currency prefix/numeral parts, feeding the dashboard
    /// hero display so the currency prefix can render smaller than the figure.
    var netWorthParts: [MoneyFormat.MoneyParts] {
        MoneyFormat.aggregateParts(netWorthBreakdown)
    }

    var totalSpendFormatted: String {
        MoneyFormat.aggregate(spendingTotalBreakdown)
    }

    // MARK: - Use Cases

    private let getNetWorthUseCase: GetNetWorthUseCase
    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getSpendingByCategoryUseCase: GetSpendingByCategoryUseCase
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
        netWorthBreakdown = output.netWorthBreakdown
        nonAccountNetWorth = output.assetsTotal - output.liabilitiesTotal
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
        spendingTotalBreakdown = spending.reduce(into: MoneyBreakdown()) { $0.add($1.breakdown) }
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
        let fmt: (Double) -> String = { $0.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0))) }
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

    /// Builds a truthful daily net-worth series by walking transactions forward
    /// from the pre-transaction account balance. Only the account portion of net
    /// worth moves with the ledger; assets and liabilities have no per-day history,
    /// so their net contribution (`nonAccountNetWorth`) is held constant across
    /// every point rather than being folded into the transaction rewind.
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

        // Split net worth into its account portion (which moves with the ledger)
        // and the constant assets−liabilities offset. Rewinding only the account
        // portion keeps the chart honest when the ledger contains assets or
        // liabilities — otherwise their value leaks into the transaction rewind
        // and every historical point is wrong by (assets − liabilities).
        // Convert each transaction into the display currency by its own
        // account's currency, so the rewound series matches the converted
        // net-worth headline (which sums account balances in display currency).
        let display = AppPreferences.displayCurrencyCode
        let converter = CurrencyConverter.shared
        let currencyByAccount = Dictionary(
            allAccounts.map { ($0.id, $0.currency) },
            uniquingKeysWith: { first, _ in first }
        )
        func convertedAmount(_ tx: Transaction) -> Double {
            let value = converter.convert(tx.amount, from: currencyByAccount[tx.accountId] ?? display, to: display)
            return NSDecimalNumber(decimal: value).doubleValue
        }

        let offset = NSDecimalNumber(decimal: nonAccountNetWorth).doubleValue
        let currentWorth = NSDecimalNumber(decimal: netWorth).doubleValue
        let accountsNow = currentWorth - offset
        let totalChange = sortedTransactions.reduce(0.0) { $0 + convertedAmount($1) }
        var runningAccounts = accountsNow - totalChange

        var points: [NetWorthDataPoint] = []
        var txIndex = 0
        var day = startDay
        while day <= endDay {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            while txIndex < sortedTransactions.count, sortedTransactions[txIndex].date < nextDay {
                runningAccounts += convertedAmount(sortedTransactions[txIndex])
                txIndex += 1
            }
            points.append(NetWorthDataPoint(date: day, amount: runningAccounts + offset))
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

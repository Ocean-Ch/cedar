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
    var categorySlices: [TreeRingSlice] = []
    /// Top spending categories for the current month, descending by amount. Drives
    /// the Dashboard "Top Categories" card. Capped at `topCategoriesLimit`.
    var topCategories: [TopCategorySpend] = []
    var spendingTrajectory: [SpendingDataPoint] = []
    /// Net worth snapshots over time. Empty until historical tracking is implemented (Phase 5).
    var netWorthHistory: [NetWorthDataPoint] = []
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
    private let getSpendingByCategoryUseCase: GetSpendingByCategoryUseCase
    private let getSpendingOverTimeUseCase: GetSpendingOverTimeUseCase
    private let deleteTransactionUseCase: DeleteTransactionUseCase
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getNetWorthUseCase = container.getNetWorth
        self.getTransactionsUseCase = container.getTransactions
        self.getSpendingByCategoryUseCase = container.getSpendingByCategory
        self.getSpendingOverTimeUseCase = container.getSpendingOverTime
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
            try loadSpendingTrajectory()
            rebuildNetWorthHistoryPlaceholder()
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
        // Phase 1B: historical delta not yet tracked. Hardcode placeholder.
        netWorthDelta = "+4.2%"
        isDeltaPositive = true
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
        // Source slice colors from each category's own hue so the rings echo
        // the colorful CategoryCard grid — keeps Dashboard and Categories cohesive.
        categorySlices = spending.map { item in
            TreeRingSlice(
                label: item.category.name,
                value: NSDecimalNumber(decimal: item.amount).doubleValue,
                color: Color.from(categoryColor: item.category.color)
            )
        }
        categoryMap = Dictionary(
            uniqueKeysWithValues: spending.map { ($0.category.id, $0.category) }
        )

        let top = Array(spending.prefix(topCategoriesLimit))
        let topTotal = top.reduce(Decimal(0)) { $0 + $1.amount }
        topCategories = top.map { item in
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
                color: Color.from(categoryColor: item.category.color),
                amount: amount,
                share: share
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

    /// Phase 1B fallback:
    /// historical net-worth snapshots are not persisted yet, so derive a gentle
    /// month-by-month trend from current net worth + spending trajectory.
    @MainActor
    private func rebuildNetWorthHistoryPlaceholder() {
        guard netWorthHistory.isEmpty else { return }
        let ordered = spendingTrajectory.sorted { $0.date < $1.date }
        guard !ordered.isEmpty else { return }

        let currentWorth = NSDecimalNumber(decimal: netWorth).doubleValue
        let monthlyInfluence = ordered.map { max(0, $0.amount) * 0.18 }
        let totalInfluence = monthlyInfluence.reduce(0, +)

        var runningWorth = max(0, currentWorth - totalInfluence)
        var points: [NetWorthDataPoint] = []

        for (index, point) in ordered.enumerated() {
            runningWorth += monthlyInfluence[index]
            points.append(
                NetWorthDataPoint(
                    date: point.date,
                    amount: runningWorth
                )
            )
        }

        // Normalize so the newest point aligns exactly with current net worth.
        if let lastPoint = points.last {
            let adjustment = currentWorth - lastPoint.amount
            points = points.map {
                NetWorthDataPoint(
                    date: $0.date,
                    amount: $0.amount + adjustment
                )
            }
        }

        netWorthHistory = points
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
        let amounts: [Double] = [310_000, 318_000, 312_000, 325_000, 341_000, 352_000, 360_000]
        vm.netWorthHistory = (-6...0).map { offset in
            NetWorthDataPoint(
                date: calendar.date(byAdding: .month, value: offset, to: now)!,
                amount: amounts[offset + 6]
            )
        }
        return vm
    }
}

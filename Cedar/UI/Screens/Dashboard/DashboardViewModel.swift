import SwiftUI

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
    var spendingTrajectory: [SpendingDataPoint] = []
    /// Net worth snapshots over time. Empty until historical tracking is implemented (Phase 5).
    var netWorthHistory: [NetWorthDataPoint] = []
    var isLoading = false
    var errorMessage: String? = nil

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
        let colors = TreeRingChart.defaultColors(for: spending.count)
        categorySlices = zip(spending, colors).map { item, color in
            TreeRingSlice(
                label: item.category.name,
                value: NSDecimalNumber(decimal: item.amount).doubleValue,
                color: color
            )
        }
        categoryMap = Dictionary(
            uniqueKeysWithValues: spending.map { ($0.category.id, $0.category) }
        )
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
            TreeRingSlice(label: "Essentials", value: 64, color: .appPrimary),
            TreeRingSlice(label: "Growth",     value: 22, color: .appSecondary),
            TreeRingSlice(label: "Leisure",    value: 14, color: .appTertiary),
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

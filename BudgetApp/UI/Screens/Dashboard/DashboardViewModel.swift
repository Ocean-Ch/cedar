import SwiftUI

// MARK: - DashboardViewModel
// Owns the use cases for aggregate net worth, recent transactions,
// category spending (Budget Health TreeRingChart), and spending over time
// (Spending Trajectory SpendingBarChart).

@Observable
final class DashboardViewModel {

    // MARK: - State

    var netWorth: Decimal = 0
    var netWorthDelta: String = ""
    var isDeltaPositive: Bool = true
    var recentTransactions: [Transaction] = []
    var categoryMap: [UUID: Category] = [:]
    var categorySlices: [TreeRingSlice] = []
    var spendingDataPoints: [SpendingDataPoint] = []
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

    // MARK: - Init

    init(container: DependencyContainer) {
        self.getNetWorthUseCase = container.getNetWorth
        self.getTransactionsUseCase = container.getTransactions
        self.getSpendingByCategoryUseCase = container.getSpendingByCategory
        self.getSpendingOverTimeUseCase = container.getSpendingOverTime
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
            try loadSpendingOverTime()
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
    private func loadSpendingOverTime() throws {
        let calendar = Calendar.current
        let now = Date()
        guard
            let monthStart = calendar.dateInterval(of: .month, for: now)?.start,
            let sixMonthsAgo = calendar.date(byAdding: .month, value: -6, to: monthStart)
        else { return }

        let interval = DateInterval(start: sixMonthsAgo, end: now)
        let points = try getSpendingOverTimeUseCase.execute(
            .init(interval: interval, granularity: .monthly)
        )
        spendingDataPoints = points.map { point in
            let isCurrentMonth = calendar.isDate(point.date, equalTo: now, toGranularity: .month)
            return SpendingDataPoint(
                date: point.date,
                amount: NSDecimalNumber(decimal: point.amount).doubleValue,
                isProjected: isCurrentMonth
            )
        }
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
        vm.spendingDataPoints = (-6...0).map { offset in
            let date = calendar.date(byAdding: .month, value: offset, to: now)!
            return SpendingDataPoint(
                date: date,
                amount: [3200, 4100, 2800, 5500, 3900, 4800, 3600][offset + 6],
                isProjected: offset == 0
            )
        }
        return vm
    }
}

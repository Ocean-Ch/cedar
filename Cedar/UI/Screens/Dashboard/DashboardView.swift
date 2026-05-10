import SwiftUI

// MARK: - DashboardView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. Aggregate value header (label + display balance + delta pill)
//   2. Two-column chart row: net-worth line card (~60%) | Budget Health card (~40%)
//   3. Recent Activity section: SectionHeader + TransactionRow list

struct DashboardView: View {
    @State private var viewModel: DashboardViewModel
    @State private var selectedNetWorthRange: NetWorthRange = .allTime
    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?
    private let topCardHeight: CGFloat = 430

    init(viewModel: DashboardViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xxl) {
                headerSection
                chartsRow
                recentActivitySection
            }
            .frame(maxWidth: 1240, alignment: .leading)
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.lg)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeEditViewModel(for: txn))
                .frame(minWidth: 1040, idealWidth: 1120, minHeight: 720, idealHeight: 780)
        }
        .alert(
            "Delete this transaction?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { txn in
            Button("Delete", role: .destructive) {
                viewModel.deleteTransaction(txn.id)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { txn in
            Text("\(txn.merchant) will be permanently removed.")
        }
    }
}

// MARK: - Header section

private extension DashboardView {
    var headerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Aggregate Value")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                Text(viewModel.netWorthFormatted)
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appPrimary)

                DeltaPill(label: viewModel.netWorthDelta, isPositive: viewModel.isDeltaPositive)
            }
        }
    }
}

// MARK: - Charts row

private extension DashboardView {
    var chartsRow: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            spendingTrajectoryCard
                .frame(maxWidth: .infinity)
                .layoutPriority(1)

            budgetHealthCard
                .frame(width: 400)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var spendingTrajectoryCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            HStack(alignment: .top) {
                Text("Net Worth")
                    .font(.appHeadlineSm)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.appPrimary)
            }

            if hasNetWorthData {
                NetWorthLineChart(
                    dataPoints: filteredNetWorthHistory,
                    range: selectedNetWorthRange,
                    xDomain: selectedRangeDomain
                )
                    .frame(height: 280)
            } else {
                EmptyDashboardChart()
                    .frame(height: 280)
            }

            Spacer(minLength: AppSpacing.sm)
            dashboardQuickActionsBar
        }
        .frame(maxWidth: .infinity, minHeight: topCardHeight, maxHeight: topCardHeight, alignment: .top)
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    // ── Budget Health card ────────────────────────────────────────────────

    var budgetHealthCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            Text("Budget Health")
                .font(.appHeadlineSm)
                .fontWeight(.semibold)
                .foregroundStyle(Color.appPrimary)

            BudgetHealthRings(
                slices: viewModel.categorySlices,
                centerLabel: viewModel.totalSpendFormatted,
                size: 230
            )
            .frame(maxWidth: .infinity, alignment: .center)

            Spacer(minLength: AppSpacing.sm)

            if viewModel.categorySlices.isEmpty {
                Text("No active budgets found.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.86))
                Text("+ Set budget")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.82))
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.categorySlices) { slice in
                        categoryRow(slice: slice)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: topCardHeight, maxHeight: topCardHeight, alignment: .top)
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    func categoryRow(slice: TreeRingSlice) -> some View {
        let total = viewModel.categorySlices.reduce(0) { $0 + $1.value }
        let pct = total > 0 ? Int((slice.value / total) * 100) : 0
        return HStack(spacing: AppSpacing.sm) {
            Text(slice.label)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
            Spacer()
            Text("\(pct)%")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    var dashboardQuickActionsBar: some View {
        HStack(spacing: 0) {
            ForEach(NetWorthRange.allCases) { range in
                quickActionButton(range: range)
            }
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.md)
        .background(Color.appSurfaceBright.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.full))
        .frame(maxWidth: .infinity, alignment: .center)
    }

    func quickActionButton(range: NetWorthRange) -> some View {
        let isSelected = selectedNetWorthRange == range
        return Button {
            selectedNetWorthRange = range
        } label: {
            Text(range.label)
                .appLabelStyle()
                .foregroundStyle(isSelected ? Color.appOnPrimary : Color.appPrimary)
                .padding(.horizontal, AppSpacing.sm)
                .padding(.vertical, AppSpacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.full)
                        .fill(isSelected ? Color.appPrimary : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }

    var filteredNetWorthHistory: [NetWorthDataPoint] {
        let sorted = viewModel.netWorthHistory.sorted { $0.date < $1.date }
        guard !sorted.isEmpty else { return [] }

        let calendar = Calendar.current
        let now = Date()
        let startDate = selectedNetWorthRange
            .lowerBoundDate(from: now, earliestDataPoint: sorted.first?.date) ?? now
        let startMonth = calendar.monthStart(for: startDate)
        let endMonth = calendar.monthStart(for: now)

        var valueByMonth: [Date: Double] = [:]
        for point in sorted {
            valueByMonth[calendar.monthStart(for: point.date)] = point.amount
        }

        var points: [NetWorthDataPoint] = []
        var cursor = startMonth
        while cursor <= endMonth {
            points.append(
                NetWorthDataPoint(
                    date: cursor,
                    amount: valueByMonth[cursor] ?? 0
                )
            )
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else {
                break
            }
            cursor = next
        }

        return points
    }

    var selectedRangeDomain: ClosedRange<Date> {
        let calendar = Calendar.current
        let now = Date()
        let sorted = viewModel.netWorthHistory.sorted { $0.date < $1.date }
        let startDate = selectedNetWorthRange
            .lowerBoundDate(from: now, earliestDataPoint: sorted.first?.date) ?? now
        return calendar.monthStart(for: startDate)...now
    }

}

enum NetWorthRange: String, CaseIterable, Identifiable {
    case oneMonth
    case threeMonths
    case oneYear
    case fiveYears
    case allTime

    var id: String { rawValue }

    var label: String {
        switch self {
        case .oneMonth: "1M"
        case .threeMonths: "3M"
        case .oneYear: "1Y"
        case .fiveYears: "5Y"
        case .allTime: "All Time"
        }
    }

    func lowerBoundDate(from referenceDate: Date, earliestDataPoint: Date? = nil) -> Date? {
        let calendar = Calendar.current
        switch self {
        case .oneMonth:
            return calendar.date(byAdding: .month, value: -1, to: referenceDate)
        case .threeMonths:
            return calendar.date(byAdding: .month, value: -3, to: referenceDate)
        case .oneYear:
            return calendar.date(byAdding: .year, value: -1, to: referenceDate)
        case .fiveYears:
            return calendar.date(byAdding: .year, value: -5, to: referenceDate)
        case .allTime:
            if let earliestDataPoint {
                return calendar.monthStart(for: earliestDataPoint)
            }
            return nil
        }
    }
}

private extension Calendar {
    func monthStart(for date: Date) -> Date {
        self.date(from: self.dateComponents([.year, .month], from: date)) ?? date
    }
}

private extension DashboardView {
    var hasNetWorthData: Bool {
        filteredNetWorthHistory.contains { $0.amount > 0 }
    }
}

// MARK: - Recent Activity section

private extension DashboardView {
    var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Recent Activity")
                .font(.appHeadlineSm)
                .fontWeight(.semibold)
                .foregroundStyle(Color.appPrimary)

            if viewModel.recentTransactions.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("No recent transactions")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.75))
                }
                .padding(.vertical, AppSpacing.xs)
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.recentTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        TransactionRow(
                            transaction: txn,
                            categoryName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: category?.color,
                            onEdit: { editingTransaction = txn },
                            onDelete: { pendingDelete = txn }
                        )
                        .padding(.horizontal, AppSpacing.md)
                        .background(Color.appSurfaceContainerLowest)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
                    }
                }
            }
        }
    }
}

// MARK: - DeltaPill

private struct DeltaPill: View {
    let label: String
    let isPositive: Bool

    var body: some View {
        Text(label)
            .appLabelStyle()
            .foregroundStyle(isPositive ? Color.appPrimary : Color.appOnSecondaryContainer)
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, 4)
            .background(
                isPositive ? Color.appPrimaryFixed : Color.appSecondaryContainer
            )
            .clipShape(Capsule())
    }
}

private struct EmptyDashboardChart: View {
    var body: some View {
        RoundedRectangle(cornerRadius: AppRadius.lg)
            .fill(Color.appSurface)
            .overlay {
                VStack(spacing: AppSpacing.xs) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .imageScale(.medium)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
                    Text("No data yet")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
    }
}

// MARK: - Preview

#Preview("DashboardView") {
    DashboardView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

import SwiftUI

// MARK: - DashboardView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. Aggregate value header (label + display balance + delta pill)
//   2. Two-column chart row: spending trajectory card (~60%) | Budget Health card (~40%)
//   3. Recent Activity section: SectionHeader + TransactionRow list

struct DashboardView: View {
    @State private var viewModel: DashboardViewModel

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
    }
}

// MARK: - Header section

private extension DashboardView {
    var headerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Aggregate Value")
                .appLabelStyle()
                .foregroundStyle(Color.appOnPrimaryContainer)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                Text(viewModel.netWorthFormatted)
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appOnSurface)

                DeltaPill(label: viewModel.netWorthDelta, isPositive: viewModel.isDeltaPositive)
            }
            Text(
                "Your capital trend reflects current ledger activity " +
                "across accounts, categories, and recent allocations."
            )
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .frame(maxWidth: 620, alignment: .leading)
        }
    }
}

// MARK: - Charts row

private extension DashboardView {
    var chartsRow: some View {
        HStack(alignment: .top, spacing: AppSpacing.lg) {
            spendingTrajectoryCard
                .frame(maxWidth: .infinity)
                .layoutPriority(1)

            budgetHealthCard
                .frame(width: 360)
        }
    }

    var spendingTrajectoryCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Net Worth over time")
                        .font(.appHeadlineSm)
                        .foregroundStyle(Color.appPrimary)
                    Text("Growth Observation")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
                Spacer()
                HStack(spacing: AppSpacing.md) {
                    legendDot(color: .appPrimary, label: "Current")
                    legendDot(color: .appSurfaceContainerHigh, label: "Projected")
                }
            }

            if hasSpendingData {
                SpendingBarChart(dataPoints: viewModel.spendingTrajectory)
                    .frame(height: 260)
            } else {
                EmptyDashboardChart()
                    .frame(height: 260)
            }

            dashboardQuickActionsBar
        }
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: AppSpacing.xs) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }

    // ── Budget Health card ────────────────────────────────────────────────

    var budgetHealthCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Budget Health")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimary)
                Text("Resource Allocation")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            if viewModel.categorySlices.isEmpty {
                Spacer(minLength: AppSpacing.lg)
                Text("No active budgets found.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Text("+ Set budget")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Spacer(minLength: AppSpacing.xxl)
            } else {
                TreeRingChart(
                    slices: viewModel.categorySlices,
                    centerLabel: viewModel.totalSpendFormatted
                )
                .frame(height: 220)

                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.categorySlices) { slice in
                        categoryRow(slice: slice)
                    }
                }
            }
        }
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
            quickActionButton(icon: "calendar", label: "Quarterly View")
            quickActionDivider
            quickActionButton(icon: "line.3.horizontal.decrease", label: "Filter Assets")
            quickActionDivider
            quickActionButton(icon: "square.and.arrow.up", label: "Report")
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.md)
        .background(Color.appSurfaceBright.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.full))
    }

    func quickActionButton(icon: String, label: String) -> some View {
        Button(action: {}) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: icon)
                    .imageScale(.small)
                    .fontWeight(.thin)
                Text(label)
                    .appLabelStyle()
            }
            .foregroundStyle(Color.appPrimary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, AppSpacing.xs)
        }
        .buttonStyle(.plain)
    }

    var quickActionDivider: some View {
        Rectangle()
            .fill(Color.appOutlineVariant.opacity(0.3))
            .frame(width: 1, height: 16)
    }
}

// MARK: - Recent Activity section

private extension DashboardView {
    var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(
                title: "Recent Activity",
                subtitle: "The Daily Ledger Entries",
                actionLabel: "Export CSV",
                onAction: { /* Phase 1B */ }
            )

            dashboardQuickActionsBar
                .frame(maxWidth: 500)

            if viewModel.recentTransactions.isEmpty {
                Text("+ Add transaction")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(.vertical, AppSpacing.xs)
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.recentTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        TransactionRow(
                            transaction: txn,
                            categoryName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: category?.color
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

private extension DashboardView {
    var hasSpendingData: Bool {
        viewModel.spendingTrajectory.contains { $0.amount > 0 }
    }
}

private struct EmptyDashboardChart: View {
    var body: some View {
        RoundedRectangle(cornerRadius: AppRadius.lg)
            .fill(Color.appSurface)
            .overlay {
                VStack(spacing: AppSpacing.xs) {
                    Image(systemName: "chart.bar.xaxis")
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

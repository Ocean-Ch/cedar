import SwiftUI

// MARK: - DashboardView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. Aggregate value header (label + display balance + delta pill + body text)
//   2. Two-column chart row: SpendingBarChart card (left, ~60%) | Budget Health card (right, ~40%)
//   3. Recent Activity section: SectionHeader + TransactionRow list

struct DashboardView: View {
    @State private var viewModel: DashboardViewModel

    init(viewModel: DashboardViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                headerSection
                chartsRow
                recentActivitySection
            }
            .padding(AppSpacing.xl)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
    }
}

// MARK: - Header section

private extension DashboardView {
    var headerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            // "AGGREGATE VALUE" label
            Text("Aggregate Value")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            // Balance + delta pill
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                Text(viewModel.netWorthFormatted)
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appOnSurface)

                DeltaPill(label: viewModel.netWorthDelta, isPositive: viewModel.isDeltaPositive)
            }

            // Descriptive body text
            Text("Your capital has grown steadily this quarter. The following breakdown reflects current liquidity and asset valuation across all ledger books.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Charts row

private extension DashboardView {
    var chartsRow: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            spendingCard
                .frame(maxWidth: .infinity)
                .layoutPriority(1)

            budgetHealthCard
                .frame(width: 280)
        }
    }

    // ── Spending Trajectory card ──────────────────────────────────────────

    var spendingCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // Card header
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Spending Trajectory")
                        .font(.appHeadlineSm)
                        .foregroundStyle(Color.appOnSurface)
                    Spacer()
                    // Legend
                    HStack(spacing: AppSpacing.sm) {
                        legendDot(color: .appPrimary, label: "Current")
                        legendDot(color: .appSurfaceContainerHigh, label: "Projected")
                    }
                }
                Text("Monthly Flow Observation")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            // Bar chart
            SpendingBarChart(dataPoints: viewModel.spendingDataPoints)
                .frame(height: 180)

            Divider()
                .overlay(Color.appOutlineVariant.opacity(0.15))

            // Bottom tab row
            HStack(spacing: 0) {
                chartTabLabel(icon: "calendar", label: "Quarterly View")
                Spacer()
                chartTabLabel(icon: "line.3.horizontal.decrease", label: "Filter Assets")
                Spacer()
                chartTabLabel(icon: "square.and.arrow.up", label: "Report")
            }
        }
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }

    func chartTabLabel(icon: String, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .imageScale(.small)
                .fontWeight(.thin)
            Text(label)
                .appLabelStyle()
        }
        .foregroundStyle(Color.appOnSurfaceVariant)
    }

    // ── Budget Health card ────────────────────────────────────────────────

    var budgetHealthCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // Card header
            VStack(alignment: .leading, spacing: 2) {
                Text("Budget Health")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appOnSurface)
                Text("Resource Allocation")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            // Tree ring chart
            TreeRingChart(
                slices: viewModel.categorySlices,
                centerLabel: viewModel.totalSpendFormatted
            )
            .frame(height: 180)

            Divider()
                .overlay(Color.appOutlineVariant.opacity(0.15))

            // Category breakdown rows
            VStack(spacing: AppSpacing.sm) {
                ForEach(viewModel.categorySlices) { slice in
                    categoryRow(slice: slice)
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
            Circle()
                .fill(slice.color)
                .frame(width: 6, height: 6)
            Text(slice.label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            Spacer()
            Text("\(pct)%")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurface)
        }
    }
}

// MARK: - Recent Activity section

private extension DashboardView {
    var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            SectionHeader(
                title: "Recent Activity",
                actionLabel: "Export CSV",
                onAction: { /* Phase 1B: no-op */ }
            )

            Text("The Daily Ledger Entries")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .padding(.bottom, AppSpacing.xs)

            if viewModel.recentTransactions.isEmpty {
                Text("No recent transactions.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(.vertical, AppSpacing.md)
            } else {
                VStack(spacing: 0) {
                    ForEach(viewModel.recentTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        TransactionRow(
                            transaction: txn,
                            categoryName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: category?.color
                        )
                        .padding(.horizontal, AppSpacing.sm)
                    }
                }
                .background(Color.appSurfaceContainerLowest)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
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
            .foregroundStyle(isPositive ? Color.appPrimary : Color.appSecondary)
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, 4)
            .background(
                (isPositive ? Color.appPrimary : Color.appSecondary).opacity(0.1)
            )
            .clipShape(Capsule())
    }
}

// MARK: - Preview

#Preview("DashboardView") {
    DashboardView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

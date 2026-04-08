import SwiftUI

// MARK: - AccountsView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. Date + TOTAL NET WORTH header + editorial quote
//   2. Three-column account card row
//   3. Two-column row: Recent Movement (~70%) | Sapling Report + Asset Allocation (~30%)

struct AccountsView: View {
    @State private var viewModel: AccountsViewModel
    var onNavigate: ((SidebarDestination) -> Void)?

    init(viewModel: AccountsViewModel, onNavigate: ((SidebarDestination) -> Void)? = nil) {
        _viewModel = State(initialValue: viewModel)
        self.onNavigate = onNavigate
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                headerSection
                accountCardsRow
                mainContentRow
            }
            .padding(AppSpacing.xl)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
    }
}

// MARK: - Header

private extension AccountsView {
    var headerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(viewModel.currentDateFormatted)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                Text(viewModel.netWorthFormatted)
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appOnSurface)

                AccountsDeltaPill(label: viewModel.netWorthDelta, isPositive: viewModel.isDeltaPositive)
            }

            Text("Total Net Worth")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            Text("\"Wealth is the ability to fully experience life.\" — Henry David Thoreau")
                .font(.appHeadlineItalic)
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Account Cards Row

private extension AccountsView {
    var accountCardsRow: some View {
        HStack(spacing: AppSpacing.md) {
            ForEach(viewModel.accounts.prefix(3)) { account in
                AccountCard(account: account)
                    .frame(maxWidth: .infinity)
            }
            // Fill empty slots so layout stays stable when no accounts exist.
            if viewModel.accounts.count < 3 {
                ForEach(0 ..< (3 - viewModel.accounts.count), id: \.self) { _ in
                    Color.clear.frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - Main Content Row

private extension AccountsView {
    var mainContentRow: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            recentMovementSection
                .frame(maxWidth: .infinity)
                .layoutPriority(1)

            VStack(spacing: AppSpacing.md) {
                saplingReportPanel
                assetAllocationSection
            }
            .frame(width: 260)
        }
    }
}

// MARK: - Recent Movement

private extension AccountsView {
    var recentMovementSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            SectionHeader(
                title: "Recent Movement",
                actionLabel: "View All Statement →",
                onAction: { onNavigate?(.transactions) }
            )

            if viewModel.recentTransactions.isEmpty {
                Text("No recent transactions.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(.vertical, AppSpacing.md)
            } else {
                VStack(spacing: 0) {
                    ForEach(viewModel.recentTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        let account = viewModel.accountMap[txn.accountId]
                        TransactionRow(
                            transaction: txn,
                            categoryName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: category?.color,
                            accountName: account?.name,
                            relativeTimestamp: viewModel.relativeTimestamp(for: txn)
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

// MARK: - Sapling Report Panel

private extension AccountsView {
    var saplingReportPanel: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("The Sapling Report")
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appOnPrimary)

            Text("Portfolio Insight")
                .appLabelStyle()
                .foregroundStyle(Color.appOnPrimary.opacity(0.6))

            Text("Your portfolio demonstrates strong growth momentum. Equity positions have outperformed benchmarks this quarter, while your liquidity reserves remain healthy for near-term needs.")
                .font(.appBody)
                .foregroundStyle(Color.appOnPrimary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)

            AppButton(label: "Refine Strategy", variant: .tertiary, action: { /* Phase 1B-v */ })
        }
        .padding(AppSpacing.lg)
        .background(Color.appPrimaryContainer)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}

// MARK: - Asset Allocation

private extension AccountsView {
    var assetAllocationSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Asset Allocation")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            allocationRow(label: "Equities",     percent: viewModel.equitiesPercent,    caution: false)
            allocationRow(label: "Fixed Income", percent: viewModel.fixedIncomePercent, caution: false)
            allocationRow(label: "Liquidity",    percent: viewModel.liquidityPercent,   caution: true)
        }
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    func allocationRow(label: String, percent: Double, caution: Bool) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack {
                Text(label)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Spacer()
                Text("\(Int(percent * 100))%")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            // Liquidity bar uses secondary (terracotta) to signal caution per design spec.
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: AppRadius.full)
                        .fill(Color.appSurfaceContainerHigh)
                        .frame(height: 4)
                    RoundedRectangle(cornerRadius: AppRadius.full)
                        .fill(caution ? Color.appSecondary : Color.appPrimary)
                        .frame(width: geo.size.width * CGFloat(percent), height: 4)
                }
            }
            .frame(height: 4)
        }
    }
}

// MARK: - AccountsDeltaPill

private struct AccountsDeltaPill: View {
    let label: String
    let isPositive: Bool

    var body: some View {
        Text(label)
            .appLabelStyle()
            .foregroundStyle(isPositive ? Color.appPrimary : Color.appSecondary)
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, 4)
            .background((isPositive ? Color.appPrimary : Color.appSecondary).opacity(0.1))
            .clipShape(Capsule())
    }
}

// MARK: - Preview

#Preview("AccountsView") {
    AccountsView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

import SwiftUI

// MARK: - AccountsView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. Date + TOTAL NET WORTH header + editorial quote + growth forecast card
//   2. Three-column account cards + centered "Add Account" action
//   3. Full-width Recent Movement section

struct AccountsView: View {
    @State private var viewModel: AccountsViewModel
    var onNavigate: ((SidebarDestination) -> Void)?
    var onAddAccount: (() -> Void)?

    init(
        viewModel: AccountsViewModel,
        onNavigate: ((SidebarDestination) -> Void)? = nil,
        onAddAccount: (() -> Void)? = nil
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onNavigate = onNavigate
        self.onAddAccount = onAddAccount
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                headerSection
                accountCardsSection
                recentMovementSection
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
        HStack(alignment: .bottom, spacing: AppSpacing.lg) {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text(viewModel.currentDateFormatted)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)

                Text("Total Net Worth")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)

                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                    Text(viewModel.netWorthFormatted)
                        .font(.appDisplayLg)
                        .foregroundStyle(Color.appOnSurface)

                    if viewModel.hasAccounts {
                        AccountsDeltaPill(label: viewModel.netWorthDelta, isPositive: viewModel.isDeltaPositive)
                    }
                }

                Text("\"Wealth is the ability to fully experience life.\" — Henry David Thoreau")
                    .font(.appHeadlineItalic)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)

                if !viewModel.hasAccounts {
                    Text("No accounts yet. Add your first ledger to begin tracking growth.")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .padding(.top, AppSpacing.sm)
                }
            }

            Spacer(minLength: AppSpacing.lg)

            growthForecastCard
                .frame(width: 250, height: 110)
                .opacity(viewModel.hasAccounts ? 1 : 0.65)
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

// MARK: - Account Cards

private extension AccountsView {
    var accountCardsSection: some View {
        VStack(spacing: AppSpacing.lg) {
            if viewModel.hasAccounts {
                HStack(spacing: AppSpacing.md) {
                    ForEach(viewModel.accounts.prefix(3)) { account in
                        AccountCard(account: account)
                            .frame(maxWidth: .infinity)
                    }
                    // Keep the 3-column rhythm stable when fewer accounts are present.
                    if viewModel.accounts.count < 3 {
                        ForEach(0 ..< (3 - viewModel.accounts.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            } else {
                emptyAccountsCard
            }

            Button {
                onAddAccount?()
            } label: {
                HStack(spacing: AppSpacing.sm) {
                    Image(systemName: "plus")
                        .imageScale(.small)
                        .fontWeight(.thin)
                    Text("Add Account")
                        .appLabelStyle()
                }
                .foregroundStyle(Color.appSecondary)
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.sm + 2)
                .background(Color.clear)
                .overlay {
                    RoundedRectangle(cornerRadius: AppRadius.full)
                        .stroke(Color.appSecondary.opacity(0.7), lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .center)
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
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text("No recent movement yet.")
                        .font(.appTitle)
                        .foregroundStyle(Color.appOnSurface)
                    Text("Transactions will appear here after you record entries.")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
                .padding(AppSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.appSurfaceContainerLowest)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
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

// MARK: - Supporting Cards

private extension AccountsView {
    var growthForecastCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Growth Forecast")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))

            Text(viewModel.growthForecastLabel)
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appOnSurface)
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .fill(Color.appSurfaceContainerLow)
        )
    }

    var emptyAccountsCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("No Accounts Added")
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appOnSurface)
            Text("Add your first account to start tracking balances, allocation, and movement.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}

// MARK: - Preview

#Preview("AccountsView") {
    AccountsView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

#Preview("AccountsView Empty") {
    AccountsView(viewModel: .emptyPreview)
        .frame(width: 800, height: 900)
}

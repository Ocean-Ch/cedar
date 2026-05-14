import SwiftUI

// MARK: - AccountsView
// Per-account perspective. Where Dashboard shows the trajectory of net worth,
// this screen shows its *anatomy* and *activity* — what's owned vs. owed
// right now, and how each account is moving over a selected window.
// Layout (top → bottom):
//   1. Page header — "Holdings" + range picker + Add Account button.
//   2. BalanceCompositionStrip — assets / liabilities / net (always "now").
//   3. Type-grouped account sections (Cash / Credit / Investments), each with
//      period-aware cards (sparkline + delta pill + in/out activity).
//   4. Transfers — only when at least one transfer exists.

struct AccountsView: View {
    @State private var viewModel: AccountsViewModel
    @State private var editingAccount: Account?
    @State private var pendingDelete: Account?
    var onAddAccount: (() -> Void)?

    init(
        viewModel: AccountsViewModel,
        onAddAccount: (() -> Void)? = nil
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onAddAccount = onAddAccount
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                titleSection
                if viewModel.hasAccounts {
                    compositionSection
                    ledgerControlsRow
                    ForEach(viewModel.groupedAccounts, id: \.group.id) { entry in
                        accountGroupSection(group: entry.group, accounts: entry.accounts)
                    }
                } else {
                    emptyAccountsCard
                }

                if !viewModel.transfers.isEmpty {
                    transfersSection
                }
            }
            .padding(AppSpacing.xl)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
        .sheet(item: $editingAccount, onDismiss: { viewModel.load() }) { account in
            EditAccountView(viewModel: viewModel.makeEditViewModel(for: account))
        }
        .alert(
            "Delete this account?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { account in
            Button("Delete", role: .destructive) {
                viewModel.deleteAccount(account.id)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { account in
            let count = viewModel.transactionCountMap[account.id] ?? 0
            if count == 0 {
                Text("\(account.name) will be permanently removed.")
            } else {
                Text("\(account.name) will be permanently removed along with \(count) transaction\(count == 1 ? "" : "s") tied to it. This cannot be undone.")
            }
        }
    }
}

// MARK: - Title

private extension AccountsView {
    /// Page title alone. Controls live further down, anchored to the things
    /// they actually govern — see `ledgerControlsRow`.
    var titleSection: some View {
        Text("Holdings")
            .font(.appHeadline)
            .foregroundStyle(Color.appOnSurface)
    }
}

// MARK: - Ledger controls

private extension AccountsView {
    /// Left-aligned row of period + add controls that sit between the
    /// composition strip and the first account group. Anchored to the same
    /// left margin as the serif group headings beneath it so the eye reads
    /// one continuous editorial column rather than orphaned controls
    /// floating in white space. Picker leads (frequent gesture), Add Account
    /// trails (rare action) — matching the pattern Mercury / Linear / Stripe
    /// dashboards use for content-modifying vs secondary affordances.
    var ledgerControlsRow: some View {
        HStack(spacing: AppSpacing.md) {
            ChartRangePicker(selection: $viewModel.selectedRange)
            addAccountButton
            Spacer()
            groupFilterPills
        }
    }

    /// Capsule pill row that scopes the cards section to a single account
    /// group. Lives at the right edge of the controls row — opposite the
    /// time picker — so "what window" and "which subset" read as peer
    /// controls on opposite sides of the same band.
    var groupFilterPills: some View {
        HStack(spacing: 0) {
            groupPill(label: "All", value: nil)
            ForEach(AccountGroup.allCases) { group in
                groupPill(label: group.displayName, value: group)
            }
        }
        .padding(AppSpacing.xs)
        .background(Color.appSurfaceBright.opacity(0.8))
        .clipShape(Capsule())
    }

    func groupPill(label: String, value: AccountGroup?) -> some View {
        let isSelected = viewModel.selectedGroupFilter == value
        return Button {
            viewModel.selectedGroupFilter = value
        } label: {
            Text(label)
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

    var addAccountButton: some View {
        Button {
            onAddAccount?()
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "plus")
                    .imageScale(.small)
                    .fontWeight(.thin)
                Text("Add Account")
                    .appLabelStyle()
            }
            .foregroundStyle(Color.appSecondary)
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs + 2)
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.full)
                    .stroke(Color.appSecondary.opacity(0.7), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add Account")
    }
}

// MARK: - Composition

private extension AccountsView {
    var compositionSection: some View {
        BalanceCompositionStrip(
            assets: viewModel.assetsTotal,
            liabilities: viewModel.liabilitiesTotal,
            currencyCode: viewModel.primaryCurrency
        )
    }
}

// MARK: - Grouped account sections

private extension AccountsView {
    /// One section per occupied group: a serif heading paired with a
    /// three-column row of period-aware cards. The trailing slot in the last
    /// section holds a dashed "+" placeholder so newcomers see an in-grid
    /// hook alongside the header button.
    func accountGroupSection(group: AccountGroup, accounts: [Account]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // When a group filter is active, the pill itself announces what's
            // on screen — re-stating the heading would be redundant.
            if !viewModel.isFiltered {
                Text(group.displayName)
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimary)
            }

            HStack(spacing: AppSpacing.md) {
                ForEach(accounts.prefix(3)) { account in
                    let stats = viewModel.display(for: account)
                    AccountCard(
                        account: account,
                        liveBalance: viewModel.balanceMap[account.id],
                        sparklinePoints: viewModel.periodStatsMap[account.id]?.sparkline,
                        periodChange: stats.delta,
                        periodContext: viewModel.selectedRange.contextLabel,
                        inflowFormatted: stats.inflow,
                        outflowFormatted: stats.outflow,
                        onEdit: { editingAccount = account },
                        onDelete: { pendingDelete = account }
                    )
                    .frame(maxWidth: .infinity)
                    .onTapGesture { editingAccount = account }
                }
                // Pad to three columns so card widths stay constant across
                // groups. The Add Account affordance lives in the ledger
                // controls row, not as an in-grid tile.
                if accounts.count < 3 {
                    ForEach(0 ..< (3 - accounts.count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    var emptyAccountsCard: some View {
        Text("No accounts yet.")
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .padding(AppSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appSurfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}

// MARK: - Transfers Section

private extension AccountsView {
    var transfersSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            SectionHeader(title: "Transfers")
            VStack(spacing: 0) {
                ForEach(viewModel.transfers) { txn in
                    let account = viewModel.accountMap[txn.accountId]
                    TransactionRow(
                        transaction: txn,
                        categoryName: nil,
                        categoryIcon: nil,
                        categoryColor: nil,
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

// MARK: - Preview

#Preview("AccountsView") {
    AccountsView(viewModel: .preview)
        .frame(width: 1000, height: 800)
}

#Preview("AccountsView Empty") {
    AccountsView(viewModel: .emptyPreview)
        .frame(width: 1000, height: 800)
}

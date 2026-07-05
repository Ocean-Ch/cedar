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
    @State private var editingTransaction: Transaction?
    @State private var pendingDeleteTransaction: Transaction?
    var onAddAccount: (() -> Void)?
    /// Card tap → per-account ledger (AccountDetailView), pushed on the
    /// *shell's* navigation stack (ContentView owns it — a stack nested here
    /// wasn't torn down reliably when the sidebar switched screens while a
    /// detail was pushed). Editing is reached via the card's hover pencil,
    /// not the tap.
    var onOpenAccount: ((Account) -> Void)?

    init(
        viewModel: AccountsViewModel,
        onAddAccount: (() -> Void)? = nil,
        onOpenAccount: ((Account) -> Void)? = nil
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onAddAccount = onAddAccount
        self.onOpenAccount = onOpenAccount
    }

    var body: some View {
        accountsContent
    }

    /// The Holdings page itself; account cards hand off to `onOpenAccount`
    /// so the shell can push AccountDetailView on top of it.
    var accountsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                titleSection
                compositionSection
                if viewModel.showBankOnboarding {
                    bankOnboardingCard
                }
                if viewModel.hasAccounts {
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
        // Host the shared Bank Sync flow (credentials/Link/mapping sheets +
        // unlink/disconnect alerts) so the "Connect Bank" entry and the
        // per-card synced badge can drive the same container-owned coordinator.
        .bankSyncFlowIfAvailable(viewModel.bankSync)
        // Reload once a connect/Link/sync flow settles so freshly-linked
        // accounts and their badges appear without leaving the screen.
        .onChange(of: viewModel.isBankFlowActive) { _, active in
            if !active { viewModel.load() }
        }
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
        // Transfers-section transaction editing — mirrors the Transactions screen
        // so a transfer can be opened, edited, or deleted right where it's shown.
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeTransactionEditViewModel(for: txn))
                .frame(minWidth: 1040, idealWidth: 1120, minHeight: 720, idealHeight: 780)
        }
        .alert(
            "Delete this transfer?",
            isPresented: Binding(
                get: { pendingDeleteTransaction != nil },
                set: { if !$0 { pendingDeleteTransaction = nil } }
            ),
            presenting: pendingDeleteTransaction
        ) { txn in
            Button("Delete", role: .destructive) {
                viewModel.deleteTransaction(txn.id)
                pendingDeleteTransaction = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteTransaction = nil }
        } message: { txn in
            Text("“\(txn.merchant)” and its paired leg will both be permanently removed.")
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
        // Desktop lines every control up on one band. The iPhone canvas can't
        // seat picker + pills + filter side by side, so the band becomes three
        // stacked rows in the same reading order: window, subset, actions.
        #if os(iOS)
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            ChartRangePicker(selection: $viewModel.selectedRange)
            groupFilterPills
            HStack(spacing: AppSpacing.md) {
                addAccountButton
                connectBankButton
                if viewModel.hasBankConnections {
                    syncBanksButton
                }
                Spacer(minLength: 0)
            }
        }
        #else
        HStack(spacing: AppSpacing.md) {
            ChartRangePicker(selection: $viewModel.selectedRange)
            addAccountButton
            connectBankButton
            // Only surfaces when at least one Plaid institution is
            // connected. Calls Sync Now across every connection; the
            // existing per-connection spinner state drives the disabled
            // look here too.
            if viewModel.hasBankConnections {
                syncBanksButton
            }
            Spacer()
            groupFilterPills
        }
        #endif
    }

    var addAccountButton: some View {
        PillButton(label: "Add Account", style: .secondary) {
            onAddAccount?()
        }
    }

    /// Connect a (first or additional) institution. Always available once a
    /// coordinator exists — Plaid is a core affordance, not a Settings-only
    /// one. Previews carry no coordinator, so it hides.
    @ViewBuilder
    var connectBankButton: some View {
        if viewModel.bankSync != nil {
            PillButton(icon: "building.columns", label: "Connect Bank", style: .secondary) {
                viewModel.connectBank()
            }
        }
    }

    /// Shown until the first institution is connected. A prominent callout —
    /// Plaid is a core feature, so a fresh ledger surfaces it up top rather
    /// than burying it in Settings.
    var bankOnboardingCard: some View {
        // Copy beside the CTA on desktop; stacked on iPhone, where a side-by-
        // side split leaves the copy a sliver and squeezes the pill.
        #if os(iOS)
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            bankOnboardingCopy
            PillButton(icon: "building.columns", label: "Connect Bank", style: .secondary, size: .large) {
                viewModel.connectBank()
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: AppRadius.xl).fill(Color.appSurfaceContainerLowest))
        #else
        HStack(alignment: .center, spacing: AppSpacing.lg) {
            bankOnboardingCopy
            Spacer(minLength: AppSpacing.md)
            PillButton(icon: "building.columns", label: "Connect Bank", style: .secondary, size: .large) {
                viewModel.connectBank()
            }
        }
        .padding(AppSpacing.lg)
        .background(RoundedRectangle(cornerRadius: AppRadius.xl).fill(Color.appSurfaceContainerLowest))
        #endif
    }

    var bankOnboardingCopy: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("Connect your bank")
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)
            Text("Import transactions automatically with your own Plaid account. No subscription required.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    var syncBanksButton: some View {
        if viewModel.isSyncingBanks {
            HStack(spacing: AppSpacing.xs) {
                ProgressView().controlSize(.small)
                Text("Syncing…")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        } else {
            PillButton(
                icon: "arrow.triangle.2.circlepath",
                label: "Sync Banks",
                style: .secondary
            ) {
                viewModel.syncBankAccounts()
            }
        }
    }

    /// Capsule pill row that scopes the cards section to a single account
    /// group. Lives at the right edge of the controls row — opposite the
    /// time picker — so "what window" and "which subset" read as peer
    /// controls on opposite sides of the same band.
    var groupFilterPills: some View {
        SegmentedPillPicker<AccountGroup?>(
            segments: [.init(label: "All", value: nil)]
                + AccountGroup.allCases.map {
                    .init(label: $0.displayName, value: $0)
                },
            selection: $viewModel.selectedGroupFilter
        )
    }
}

// MARK: - Composition

private extension AccountsView {
    var compositionSection: some View {
        BalanceCompositionStrip(
            assetSlices: assetSlicesForDisplay,
            liabilitySlices: liabilitySlicesForDisplay,
            currencyCode: viewModel.primaryCurrency
        )
    }

    /// Assets-side slices. When the user has no accounts at all, we inject
    /// $0 placeholders for the standard asset groups (Cash, Investments) so
    /// the legend still reads as a balance-sheet preview rather than going
    /// blank. Once any account exists, only groups that actually carry mass
    /// surface — adding a noisy "$0 Investments" row alongside real data
    /// would dilute the read.
    var assetSlicesForDisplay: [BalanceCompositionSlice] {
        if viewModel.assetsByGroup.isEmpty && viewModel.liabilitiesByGroup.isEmpty {
            return [AccountGroup.cash, .investments].map { group in
                BalanceCompositionSlice(
                    id: group.id, label: group.displayName,
                    amount: 0, color: assetTint(for: group)
                )
            }
        }
        return viewModel.assetsByGroup.map { entry in
            BalanceCompositionSlice(
                id: entry.group.id, label: entry.group.displayName,
                amount: entry.amount, color: assetTint(for: entry.group)
            )
        }
    }

    /// Liabilities-side slices. Same placeholder rule as the assets side —
    /// Credit appears as a $0 row only when the user has no accounts yet.
    var liabilitySlicesForDisplay: [BalanceCompositionSlice] {
        if viewModel.assetsByGroup.isEmpty && viewModel.liabilitiesByGroup.isEmpty {
            return [AccountGroup.credit].map { group in
                BalanceCompositionSlice(
                    id: group.id, label: group.displayName,
                    amount: 0, color: liabilityTint(for: group)
                )
            }
        }
        return viewModel.liabilitiesByGroup.map { entry in
            BalanceCompositionSlice(
                id: entry.group.id, label: entry.group.displayName,
                amount: entry.amount, color: liabilityTint(for: entry.group)
            )
        }
    }

    /// Asset-side tints: full gold for Cash (the everyday rhythm), a softer
    /// gold for Investments so the eye can tell the two sub-segments apart
    /// without leaving the primary family.
    private func assetTint(for group: AccountGroup) -> Color {
        switch group {
        case .cash:        Color.appPrimary
        case .investments: Color.appPrimary.opacity(0.55)
        case .credit:      Color.appPrimary // unreachable: credit is a liability
        }
    }

    /// Liabilities currently collapse to a single group (Credit). Kept as a
    /// switch so adding loans/mortgages later just needs another case.
    private func liabilityTint(for group: AccountGroup) -> Color {
        switch group {
        case .credit: Color.appSecondaryContainer
        default:      Color.appSecondaryContainer.opacity(0.55)
        }
    }
}

// MARK: - Grouped account sections

private extension AccountsView {
    /// One section per occupied group: a serif heading over a wrapping
    /// three-column grid of period-aware cards. Groups with more than three
    /// accounts spill onto additional rows rather than being clipped; the
    /// fixed columns keep every card the same width, including a short final
    /// row.
    func accountGroupSection(group: AccountGroup, accounts: [Account]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // When a group filter is active, the pill itself announces what's
            // on screen — re-stating the heading would be redundant.
            if !viewModel.isFiltered {
                Text(group.displayName)
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimary)
            }

            // Three fixed columns on the desktop canvas; a single full-width
            // column on iPhone — a third of 393pt can't hold a balance,
            // sparkline, and flow chips.
            #if os(iOS)
            let columns = [GridItem(.flexible(), spacing: AppSpacing.md)]
            #else
            let columns = [
                GridItem(.flexible(), spacing: AppSpacing.md),
                GridItem(.flexible(), spacing: AppSpacing.md),
                GridItem(.flexible(), spacing: AppSpacing.md),
            ]
            #endif
            LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                ForEach(accounts) { account in
                    let stats = viewModel.display(for: account)
                    let synced = viewModel.syncedInfo(for: account.id)
                    AccountCard(
                        account: account,
                        liveBalance: viewModel.balanceMap[account.id],
                        sparklinePoints: viewModel.periodStatsMap[account.id]?.sparkline,
                        periodChange: stats.delta,
                        periodContext: viewModel.selectedRange.contextLabel,
                        inflowFormatted: stats.inflow,
                        outflowFormatted: stats.outflow,
                        transfersInFormatted: stats.transfersIn,
                        transfersOutFormatted: stats.transfersOut,
                        onEdit: { editingAccount = account },
                        onDelete: { pendingDelete = account },
                        syncBadgeInstitution: synced?.institutionName,
                        onUnlinkSynced: synced == nil ? nil : { viewModel.requestUnlinkSynced(accountId: account.id) }
                    )
                    .frame(maxWidth: .infinity)
                    // Tap opens the account's ledger; editing stays on the
                    // hover pencil (onEdit above).
                    .onTapGesture { onOpenAccount?(account) }
                }
            }
        }
    }

    /// Empty state for the Accounts surface. The zeroed composition strip
    /// above already communicates "nothing here yet" via its neutral track,
    /// so the empty state collapses to a single outlined pill — no redundant
    /// "No accounts yet" copy. Matches the Budgets tab's empty vocabulary.
    var emptyAccountsCard: some View {
        PillButton(
            label: "Add account",
            style: .secondary,
            size: .large
        ) {
            onAddAccount?()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xxl * 1.5)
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
                        currencyCode: account?.currency,
                        categoryName: nil,
                        categoryIcon: nil,
                        categoryColor: nil,
                        accountName: account?.name,
                        relativeTimestamp: viewModel.relativeTimestamp(for: txn),
                        onEdit: { editingTransaction = txn },
                        onDelete: { pendingDeleteTransaction = txn },
                        pairedLegs: viewModel.pairedLegs(for: txn),
                        onUnmarkTransfer: { viewModel.unmarkTransfer(txn.id) }
                    )
                    .padding(.horizontal, AppSpacing.sm)
                    .contextMenu {
                        Button {
                            viewModel.unmarkTransfer(txn.id)
                        } label: {
                            Label("Unmark Transfer", systemImage: "arrow.left.arrow.right")
                        }
                        Button(role: .destructive) {
                            pendingDeleteTransaction = txn
                        } label: {
                            Label("Delete Transfer", systemImage: "trash")
                        }
                    }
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

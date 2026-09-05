#if os(iOS)
import SwiftUI

// MARK: - iPhoneAccountsView
// Holdings on the phone. The desktop page is a grid of rich cards under three
// control rows; the phone is a list. Layout (top → bottom):
//
//   1. No page title (the tab bar names the screen); the bar's "+" opens a
//      menu of the page's own actions (Add Account · Connect Bank · Sync).
//   2. Composition — assets vs liabilities, on the page surface.
//   3. Range pills — the one control on the page; it governs the per-row
//      deltas. The desktop's group filter is gone: the group headings below
//      already partition the list.
//   4. One row group per account group. Tap a row → that account's ledger.
//      Long-press → Edit / Delete / Unlink.
//   5. A quiet trailing group: Transfers (count) → transfer list, and — only
//      until the first institution is linked — Connect your bank.

struct iPhoneAccountsView: View {
    var viewModel: AccountsViewModel
    var onAddAccount: () -> Void

    @State private var editingAccount: Account?
    @State private var pendingDelete: Account?
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: iPhoneLayout.sectionGap) {
                CompositionSection(
                    assetSlices: viewModel.assetSlicesForDisplay,
                    liabilitySlices: viewModel.liabilitySlicesForDisplay,
                    currencyCode: viewModel.primaryCurrency
                )

                if viewModel.hasAccounts {
                    rangePicker
                    ForEach(viewModel.groupedAccounts, id: \.group.id) { entry in
                        group(entry.group, accounts: entry.accounts)
                    }
                } else {
                    emptyState
                }

                trailingLinks
            }
            .padding(.horizontal, iPhoneLayout.margin)
            .padding(.top, AppSpacing.sm)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.appSurface)
        .iPhoneSoftEdge()
        // No page title: the tab bar already names the screen, and the
        // composition figures are the page's own headline.
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                addMenu
            }
        }
        .navigationDestination(for: Account.self) { account in
            iPhoneAccountDetailView(
                viewModel: viewModel.makeAccountDetailViewModel(for: account),
                onEdit: { editingAccount = account }
            )
        }
        .navigationDestination(for: TransfersDestination.self) { _ in
            iPhoneTransfersView(viewModel: viewModel)
        }
        .onAppear {
            viewModel.load()
            #if DEBUG
            switch iPhoneDebugRoute.route {
            case "account":   if let first = viewModel.accounts.first, path.isEmpty { path.append(first) }
            case "transfers": if path.isEmpty { path.append(TransfersDestination()) }
            default: break
            }
            #endif
        }
        .refreshable { viewModel.load() }
        .bankSyncFlowIfAvailable(viewModel.bankSync)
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
    }

    /// Hashable marker so the Transfers list can be pushed by value.
    struct TransfersDestination: Hashable {}
}

// MARK: - Toolbar

private extension iPhoneAccountsView {
    var addMenu: some View {
        Menu {
            Button(action: onAddAccount) {
                Label("Add Account", systemImage: "plus")
            }
            if viewModel.bankSync != nil {
                Button { viewModel.connectBank() } label: {
                    Label("Connect Bank", systemImage: "building.columns")
                }
            }
            if viewModel.hasBankConnections {
                Button { viewModel.syncBankAccounts() } label: {
                    Label(viewModel.isSyncingBanks ? "Syncing…" : "Sync Banks", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(viewModel.isSyncingBanks)
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
    }
}

// MARK: - Controls

private extension iPhoneAccountsView {
    var rangePicker: some View {
        SegmentedPillPicker(
            segments: ChartRange.allCases.map { .init(label: $0.label, value: $0) },
            selection: Binding(
                get: { viewModel.selectedRange },
                set: { viewModel.selectedRange = $0 }
            )
        )
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: - Groups

private extension iPhoneAccountsView {
    func group(_ group: AccountGroup, accounts: [Account]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm + 2) {
            Text(group.displayName)
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)

            iPhoneRowGroup {
                ForEach(accounts) { account in
                    let synced = viewModel.syncedInfo(for: account.id)
                    NavigationLink(value: account) {
                        AccountRow(
                            account: account,
                            balance: viewModel.balanceMap[account.id] ?? account.openingBalance,
                            periodChange: viewModel.display(for: account).delta,
                            syncedInstitution: synced?.institutionName
                        )
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { editingAccount = account } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        if synced != nil {
                            Button { viewModel.requestUnlinkSynced(accountId: account.id) } label: {
                                Label("Unlink from Bank", systemImage: "link.badge.plus")
                            }
                        }
                        Button(role: .destructive) { pendingDelete = account } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    /// The zeroed composition above already says "nothing here yet"; the
    /// empty state is just the action that fills it.
    var emptyState: some View {
        PillButton(label: "Add account", style: .secondary, size: .large, action: onAddAccount)
            .frame(maxWidth: .infinity)
            .padding(.vertical, AppSpacing.xxl)
    }

    @ViewBuilder
    var trailingLinks: some View {
        let showTransfers = !viewModel.transfers.isEmpty
        let showConnect = viewModel.showBankOnboarding && viewModel.hasAccounts
        if showTransfers || showConnect {
            iPhoneRowGroup {
                if showTransfers {
                    NavigationLink(value: TransfersDestination()) {
                        iPhoneDisclosureLabel(
                            icon: "arrow.left.arrow.right",
                            label: "Transfers",
                            value: "\(viewModel.transfers.count)"
                        )
                    }
                    .buttonStyle(.plain)
                }
                if showConnect {
                    iPhoneDisclosureRow(
                        icon: "building.columns",
                        label: "Connect your bank",
                        action: { viewModel.connectBank() }
                    )
                }
            }
        }
    }
}

// MARK: - iPhoneTransfersView
// Every transfer leg, newest first, pushed from the Holdings trailing row.
// Long-press unmarks or deletes; tap edits.

struct iPhoneTransfersView: View {
    var viewModel: AccountsViewModel
    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?

    var body: some View {
        List {
            ForEach(viewModel.transfers) { txn in
                let account = viewModel.accountMap[txn.accountId]
                Button { editingTransaction = txn } label: {
                    TransactionRow(
                        transaction: txn,
                        currencyCode: account?.currency,
                        categoryName: nil,
                        categoryIcon: nil,
                        categoryColor: nil,
                        accountName: account?.name,
                        relativeTimestamp: viewModel.relativeTimestamp(for: txn)
                    )
                }
                .buttonStyle(.plain)
                .iPhoneListRow()
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { pendingDelete = txn } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button { editingTransaction = txn } label: { Label("Edit", systemImage: "pencil") }
                    Button { viewModel.unmarkTransfer(txn.id) } label: {
                        Label("Unmark Transfer", systemImage: "arrow.left.arrow.right")
                    }
                    Button(role: .destructive) { pendingDelete = txn } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .listStyle(.plain)
        .listRowSpacing(AppSpacing.sm)
        .scrollContentBackground(.hidden)
        .background(Color.appSurface)
        .iPhoneSoftEdge()
        .navigationTitle("Transfers")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeTransactionEditViewModel(for: txn))
        }
        .alert(
            "Delete this transfer?",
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
            Text("“\(txn.merchant)” and its paired leg will both be permanently removed.")
        }
    }
}
#endif

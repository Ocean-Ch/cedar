import SwiftUI

// MARK: - AccountDetailView
// Drill-in ledger for a single account, pushed from an account card on the
// Accounts screen. Layout (top → bottom):
//   1. Header — type tag row, account name, live balance.
//   2. Scope pills — All / Transactions / Transfers with live counts.
//   3. Row list in the same rounded container the Transactions screen uses,
//      with edit/delete hover actions and the transfer popover, plus
//      "Load More Entries" pagination.

struct AccountDetailView: View {
    @State private var viewModel: AccountDetailViewModel
    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?

    init(viewModel: AccountDetailViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                header
                scopeRow
                ledgerTable
            }
            .padding(AppSpacing.xl)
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
            if txn.transferPairId != nil {
                Text("“\(txn.merchant)” and its paired leg will both be permanently removed.")
            } else {
                Text("\(txn.merchant) will be permanently removed.")
            }
        }
    }
}

// MARK: - Header

private extension AccountDetailView {
    var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: viewModel.account.type.sfSymbol)
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Text(viewModel.account.type.displayTag)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            Text(viewModel.account.name)
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)

            MoneyAmountText(
                parts: [MoneyFormat.singleParts(viewModel.liveBalance, currency: viewModel.account.currency)],
                numeralFont: .appHeadlineSm,
                prefixFont: .appLabel,
                numeralColor: .appOnSurface,
                prefixColor: .appOnSurfaceVariant
            )
        }
    }
}

// MARK: - Scope row

private extension AccountDetailView {
    var scopeRow: some View {
        HStack(spacing: AppSpacing.md) {
            SegmentedPillPicker(
                segments: [
                    .init(label: "All (\(viewModel.allCount))",                value: .all),
                    .init(label: "Transactions (\(viewModel.regularCount))",   value: .regular),
                    .init(label: "Transfers (\(viewModel.transferCount))",     value: .transfers),
                ],
                selection: $viewModel.scope
            )

            Spacer()

            Text("Showing \(viewModel.totalCount) \(viewModel.totalCount == 1 ? "Entry" : "Entries")")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }
}

// MARK: - Ledger table

private extension AccountDetailView {
    var ledgerTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            if viewModel.displayedTransactions.isEmpty {
                Text(emptyStateMessage)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(AppSpacing.md)
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.displayedTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        TransactionRow(
                            transaction: txn,
                            categoryName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: category?.color,
                            accountName: nil,
                            onEdit: { editingTransaction = txn },
                            onDelete: { pendingDelete = txn },
                            pairedLegs: viewModel.pairedLegs(for: txn),
                            onUnmarkTransfer: txn.transferPairId != nil
                                ? { viewModel.unmarkTransfer(txn.id) }
                                : nil
                        )
                        .padding(.horizontal, AppSpacing.md)
                        .contextMenu {
                            if txn.transferPairId != nil {
                                Button {
                                    viewModel.unmarkTransfer(txn.id)
                                } label: {
                                    Label("Unmark Transfer", systemImage: "arrow.left.arrow.right")
                                }
                            }
                            Button(role: .destructive) {
                                pendingDelete = txn
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.vertical, AppSpacing.sm)
            }

            if viewModel.hasMore {
                VStack(spacing: AppSpacing.sm) {
                    AppButton(label: "Load More Entries", variant: .secondary, action: {
                        viewModel.loadMore()
                    })

                    Text("Showing \(viewModel.displayedTransactions.count) of \(viewModel.totalCount)")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.lg)
            }
        }
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    var emptyStateMessage: String {
        switch viewModel.scope {
        case .all:       "No transactions on this account yet."
        case .regular:   "No spending or income on this account yet."
        case .transfers: "No transfers touch this account."
        }
    }
}

// MARK: - Preview

#Preview("AccountDetailView") {
    NavigationStack {
        AccountDetailView(viewModel: .preview)
    }
    .frame(width: 900, height: 700)
}

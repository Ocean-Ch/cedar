import SwiftUI

// MARK: - TransactionsView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. "Transactions" serif headline + two StatCards + export buttons
//   2. Filter pill row
//   3. Table header + TransactionRow list
//   4. "Load More Entries" pagination button

struct TransactionsView: View {
    @State private var viewModel: TransactionsViewModel
    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?
    @State private var pairingSource: Transaction?
    @State private var ruleEditorViewModel: RuleEditorViewModel?

    init(viewModel: TransactionsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                topSection
                filterRow
                transactionTable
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
            Text("\(txn.merchant) will be permanently removed.")
        }
        .sheet(item: $pairingSource) { source in
            transferPickerSheet(source)
        }
        // "Always categorize like this…" — rule editor seeded from a row. On
        // close, reload so a rule that categorized the backlog shows at once.
        .sheet(item: $ruleEditorViewModel, onDismiss: { viewModel.load() }) { editor in
            RuleEditorView(viewModel: editor)
        }
    }
}

// MARK: - Top section

private extension TransactionsView {
    var topSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Transactions")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)

            HStack(alignment: .top, spacing: AppSpacing.md) {
                HStack(spacing: AppSpacing.md) {
                    StatCard(label: "Net Outflow",    value: viewModel.netOutflow,    variant: .dark)
                    StatCard(label: "Total Deposits", value: viewModel.totalDeposits, variant: .dark)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Utility actions — both rendered as the lighter outlined
                // variant so neither dominates the other; they are peer
                // exporters, not a primary / secondary pair.
                HStack(spacing: AppSpacing.sm) {
                    AppButton(label: "Export CSV",           variant: .secondary, action: {})
                    AppButton(label: "Generate PDF Report",  variant: .secondary, action: {})
                }
            }
        }
    }
}

// MARK: - Filter row

private extension TransactionsView {
    var filterRow: some View {
        HStack(spacing: AppSpacing.sm) {
            FilterPill(label: "All Dates", isActive: viewModel.isDateFilterActive,     action: {})
            FilterPill(label: "Category",  isActive: viewModel.isCategoryFilterActive, action: {})
            FilterPill(label: "Tags",      isActive: viewModel.isTagFilterActive,      action: {})

            Spacer()

            Text("Showing \(viewModel.totalCount) Transactions")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }
}

// MARK: - Transaction table

private extension TransactionsView {
    var transactionTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            tableHeader
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)

            Divider()
                .overlay(Color.appOutlineVariant.opacity(0.15))

            if viewModel.displayedTransactions.isEmpty {
                Text("No transactions found.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(AppSpacing.md)
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.displayedTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        let account = viewModel.accountMap[txn.accountId]
                        TransactionRow(
                            transaction: txn,
                            categoryName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: category?.color,
                            accountName: account?.name,
                            onEdit: { editingTransaction = txn },
                            onDelete: { pendingDelete = txn },
                            pairedLegs: viewModel.pairedLegs(for: txn),
                            onUnmarkTransfer: txn.transferPairId != nil
                                ? { viewModel.unmarkTransfer(txn.id) }
                                : nil
                        )
                        .padding(.horizontal, AppSpacing.md)
                        .contextMenu {
                            if txn.transferPairId == nil {
                                Button {
                                    ruleEditorViewModel = viewModel.makeRuleEditorViewModel(seed: txn)
                                } label: {
                                    Label("Always Categorize Like This…", systemImage: "arrow.triangle.branch")
                                }
                                Button {
                                    pairingSource = txn
                                } label: {
                                    Label("Mark as Transfer…", systemImage: "arrow.left.arrow.right")
                                }
                            } else {
                                Button {
                                    viewModel.unmarkTransfer(txn.id)
                                } label: {
                                    Label("Unmark Transfer", systemImage: "arrow.left.arrow.right")
                                }
                            }
                        }
                    }
                }
                .padding(.top, AppSpacing.sm)
            }

            if viewModel.hasMore {
                VStack(spacing: AppSpacing.sm) {
                    AppButton(label: "Load More Entries", variant: .secondary, action: {
                        viewModel.loadMore()
                    })

                    Text("Showing \(viewModel.loadedCount) of \(viewModel.totalCount)")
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

    var tableHeader: some View {
        HStack(spacing: AppSpacing.md) {
            sortableHeaderLabel("Date")
                .frame(width: 100, alignment: .leading)
            sortableHeaderLabel("Description")
                .frame(maxWidth: .infinity, alignment: .leading)
            sortableHeaderLabel("Category")
                .frame(width: 140, alignment: .leading)
            sortableHeaderLabel("Amount")
                .frame(width: 100, alignment: .trailing)
        }
    }

    func sortableHeaderLabel(_ label: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
        }
    }
}

// MARK: - Transfer pairing

private extension TransactionsView {
    /// Picker for choosing the counter-leg of a manual transfer. Lists nearby
    /// opposite-sign transactions in other accounts; tapping one pairs them
    /// (cross-currency allowed) and dismisses.
    func transferPickerSheet(_ source: Transaction) -> some View {
        let candidates = viewModel.transferCandidates(for: source)
        return VStack(alignment: .leading, spacing: AppSpacing.lg) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Mark as transfer")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimary)
                Text("Pair “\(source.merchant)” (\(amountString(source))) with its matching leg in another account. Paired transfers are excluded from spending and income.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            if candidates.isEmpty {
                Text("No matching transaction found in another account within two weeks. If the money moved to an account Cedar doesn't track, there's no leg to pair here.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(.vertical, AppSpacing.md)
            } else {
                ScrollView {
                    VStack(spacing: AppSpacing.xs) {
                        ForEach(candidates) { candidate in
                            Button {
                                viewModel.markTransfer(source.id, candidate.id)
                                pairingSource = nil
                            } label: {
                                candidateRow(candidate)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 300)
            }

            HStack {
                Spacer()
                PillButton(icon: nil, label: "Cancel", style: .secondary) {
                    pairingSource = nil
                }
            }
        }
        .padding(AppSpacing.xl)
        .frame(width: 480)
        .background(Color.appSurface)
    }

    func candidateRow(_ txn: Transaction) -> some View {
        HStack(spacing: AppSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(txn.merchant)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .lineLimit(1)
                Text("\(viewModel.accountMap[txn.accountId]?.name ?? "—") · \(txn.date.formatted(.dateTime.month(.abbreviated).day()))")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            Spacer(minLength: AppSpacing.sm)
            Text(amountString(txn))
                .font(.appBody)
                .monospacedDigit()
                .foregroundStyle(txn.amount > 0 ? Color.appPrimary : Color.appOnSurface)
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        .contentShape(Rectangle())
    }

    /// Amount in the transaction's *own* account currency, with an explicit sign.
    func amountString(_ txn: Transaction) -> String {
        let currency = viewModel.accountMap[txn.accountId]?.currency ?? AppPreferences.displayCurrencyCode
        let magnitude = abs(NSDecimalNumber(decimal: txn.amount).doubleValue)
            .formatted(.currency(code: currency))
        return (txn.amount < 0 ? "−" : "+") + magnitude
    }
}

// MARK: - Preview

#Preview("TransactionsView") {
    TransactionsView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

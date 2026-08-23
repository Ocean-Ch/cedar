import SwiftUI

// MARK: - AccountDetailView
// Drill-in ledger for a single account, pushed from an account card on the
// Accounts screen — the card's vocabulary expanded to page scale. Layout
// (top → bottom):
//   1. Header band — type tag + serif name on the left; balance + delta pill
//      and the in/out/transfer chips on the right, so the band fills the
//      page width the way the composition strip does on Holdings.
//   2. Full-width balance sparkline for the selected range.
//   3. Controls row — range picker (governs the header stats) leading, scope
//      pills (All / Transactions / Transfers, governing the list) trailing.
//   4. Row list in the same rounded container the Transactions screen uses,
//      with edit/delete hover actions and the transfer popover, plus
//      "Load More Entries" pagination.

struct AccountDetailView: View {
    @State private var viewModel: AccountDetailViewModel
    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?
    /// Set by the Reconcile control; drives the confirm that spells out the
    /// institution-wide blast radius before anything is rewritten.
    @State private var pendingReconcile: AccountDetailViewModel.ReconcileScope?

    init(viewModel: AccountDetailViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                header
                controlsRow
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
        // Reconcile is per-connection and rewrites opening balances, so it
        // confirms first — from one account's page it isn't otherwise obvious
        // that the whole institution is in scope.
        .alert(
            "Reconcile balances with \(pendingReconcile?.institutionName ?? "this bank")?",
            isPresented: Binding(
                get: { pendingReconcile != nil },
                set: { if !$0 { pendingReconcile = nil } }
            ),
            presenting: pendingReconcile
        ) { scope in
            Button("Reconcile") {
                viewModel.reconcileBalances(scope: scope)
                pendingReconcile = nil
            }
            Button("Cancel", role: .cancel) { pendingReconcile = nil }
        } message: { scope in
            let count = scope.linkedAccountCount
            if count <= 1 {
                Text("Cedar will recalculate this account's balance to match what \(scope.institutionName) reports now. An opening balance you set by hand will be overwritten.")
            } else {
                Text("Cedar will recalculate the balances of all \(count) accounts linked to \(scope.institutionName), not just this one, to match what the bank reports now. Opening balances you set by hand will be overwritten.")
            }
        }
    }
}

// MARK: - Header

private extension AccountDetailView {
    /// Title on the left, money on the right — the two anchors of the band
    /// sit at opposite margins so the header owns the full page width, then
    /// the sparkline underlines both.
    var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            HStack(alignment: .top, spacing: AppSpacing.lg) {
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
                }

                Spacer(minLength: AppSpacing.lg)

                VStack(alignment: .trailing, spacing: AppSpacing.sm) {
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                        MoneyAmountText(
                            parts: [MoneyFormat.singleParts(viewModel.liveBalance, currency: viewModel.account.currency)],
                            numeralFont: .appHeadline,
                            prefixFont: .appLabel,
                            numeralColor: .appOnSurface,
                            prefixColor: .appOnSurfaceVariant
                        )
                        if let delta = viewModel.headerDisplay.delta {
                            DeltaPill(
                                label: delta.label,
                                context: viewModel.selectedRange.contextLabel,
                                isPositive: delta.isPositive
                            )
                        }
                    }
                    flowChips
                }
            }

            // Full-width balance silhouette for the selected range — the
            // card's sparkline at page scale.
            if viewModel.sparklinePoints.count >= 2 {
                AccountSparkline(points: viewModel.sparklinePoints)
                    .frame(height: 48)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// IN / OUT / transfer chips under the balance, reusing the card's
    /// per-type semantics: cash reads in/out, credit reads paid/charged with
    /// inverted arrows, investments show nothing (cash flow isn't the
    /// meaningful signal there).
    @ViewBuilder
    var flowChips: some View {
        let display = viewModel.headerDisplay
        switch viewModel.account.type {
        case .chequing, .savings, .cash:
            flowChipsRow(
                display,
                positiveLabel: "in", positiveArrow: "arrow.up.right",
                negativeLabel: "out", negativeArrow: "arrow.down.right"
            )
        case .credit:
            flowChipsRow(
                display,
                positiveLabel: "paid", positiveArrow: "arrow.down.right",
                negativeLabel: "charged", negativeArrow: "arrow.up.right"
            )
        case .investment:
            EmptyView()
        }
    }

    func flowChipsRow(
        _ display: (inflow: String?, outflow: String?, transfersIn: String?, transfersOut: String?, delta: (label: String, isPositive: Bool)?),
        positiveLabel: String, positiveArrow: String,
        negativeLabel: String, negativeArrow: String
    ) -> some View {
        HStack(spacing: AppSpacing.sm) {
            if let inflow = display.inflow {
                FlowChip(amount: inflow, label: positiveLabel, arrow: positiveArrow, arrowTint: Color.appPrimary.opacity(0.7))
            }
            if display.inflow != nil && display.outflow != nil {
                FlowChip.Separator()
            }
            if let outflow = display.outflow {
                FlowChip(amount: outflow, label: negativeLabel, arrow: negativeArrow, arrowTint: Color.appOnSecondaryContainer.opacity(0.7))
            }
            // Transfers: one ⇄ chip per direction, gross — a window holding
            // both an inbound and an outbound move shows both, never a net.
            if let transfersIn = display.transfersIn {
                if display.inflow != nil || display.outflow != nil {
                    FlowChip.Separator()
                }
                FlowChip(
                    amount: transfersIn,
                    label: "in",
                    arrow: "arrow.left.arrow.right",
                    arrowTint: Color.appOnSurfaceVariant.opacity(0.6)
                )
            }
            if let transfersOut = display.transfersOut {
                if display.inflow != nil || display.outflow != nil || display.transfersIn != nil {
                    FlowChip.Separator()
                }
                FlowChip(
                    amount: transfersOut,
                    label: "out",
                    arrow: "arrow.left.arrow.right",
                    arrowTint: Color.appOnSurfaceVariant.opacity(0.6)
                )
            }
        }
    }
}

// MARK: - Controls row

private extension AccountDetailView {
    /// Range picker leads (it governs the header stats above), scope pills
    /// trail (they govern the list below) — the same "what window" vs
    /// "which subset" split the Holdings controls row uses. No "Showing N"
    /// count here; the active pill's label already carries it.
    var controlsRow: some View {
        HStack(spacing: AppSpacing.md) {
            ChartRangePicker(selection: $viewModel.selectedRange)

            // Only surfaces on Plaid-linked accounts. Sits here rather than in
            // the header band so the balance keeps its own uncluttered column,
            // and beside the picker because Holdings uses the same "picker
            // leads, action pills follow" vocabulary.
            reconcileControl

            Spacer()

            SegmentedPillPicker(
                segments: [
                    .init(label: "All (\(viewModel.allCount))",                value: .all),
                    .init(label: "Transactions (\(viewModel.regularCount))",   value: .regular),
                    .init(label: "In (\(viewModel.inflowCount))",              value: .inflows),
                    .init(label: "Out (\(viewModel.outflowCount))",            value: .outflows),
                    .init(label: "Transfers (\(viewModel.transferCount))",     value: .transfers),
                ],
                selection: $viewModel.scope
            )
        }
    }

    /// Reconcile entry for a bank-linked account: a Cedar pill rather than a
    /// right-click menu, so it stays in the app's own visual language. Swaps
    /// to an inline spinner while running, matching the Holdings sync button.
    @ViewBuilder
    var reconcileControl: some View {
        if let scope = viewModel.reconcileScope {
            if viewModel.isReconciling {
                HStack(spacing: AppSpacing.xs) {
                    ProgressView().controlSize(.small)
                    Text("Reconciling…")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            } else {
                PillButton(
                    icon: "arrow.triangle.2.circlepath",
                    label: "Reconcile",
                    style: .secondary
                ) {
                    pendingReconcile = scope
                }
                .help("Recalculate balances to match what \(scope.institutionName) reports now — fixes drift from a missed or adjusted transaction. Rarely needed.")
            }
        }
    }
}

// MARK: - Ledger table

private extension AccountDetailView {
    var ledgerTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            if viewModel.displayedTransactions.isEmpty {
                // A bank-linked account still waiting on its first backfill
                // gets the explanation instead of the generic "no transactions
                // yet", which would read as "you have never used this card".
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text(viewModel.backfillNotice ?? emptyStateMessage)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                    if viewModel.backfillNotice != nil {
                        Text("Waiting on the bank")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                    }
                }
                .padding(AppSpacing.md)
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.displayedTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        TransactionRow(
                            transaction: txn,
                            currencyCode: viewModel.account.currency,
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
        case .inflows:   "No money has come into this account yet."
        case .outflows:  "No money has left this account yet."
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

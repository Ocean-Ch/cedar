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
//   3a. Brokerages only: the holdings list — positions by value, with gain
//      against cost basis and each one's share of the account.
//   4. Row list in the same rounded container the Transactions screen uses,
//      with edit/delete hover actions and the transfer popover, plus
//      "Load More Entries" pagination. On a brokerage this is the deposits
//      Cedar recorded into it.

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
                if let check = viewModel.bankCheck {
                    bankCheckNotice(check)
                }
                if !viewModel.holdings.holdings.isEmpty {
                    holdingsSection
                }
                controlsRow
                ledgerTable
            }
            .frame(maxWidth: AppSpacing.pageMaxWidth, alignment: .leading)
            .padding(AppSpacing.xl)
            // Fill the scroll view, so it — and its scrollbar — span the
            // window; the capped column above sits centered inside.
            .frame(maxWidth: .infinity)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeEditViewModel(for: txn))
                .transactionSheetFrame()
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
            Text(DeleteTransactionMessage.text(for: txn))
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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AppSpacing.md) {
                ChartRangePicker(selection: $viewModel.selectedRange)
                Spacer(minLength: AppSpacing.md)
                scopePicker
            }
            // Narrow window: the scope pills take their own line rather than
            // squeezing (see `SegmentedPillPicker`).
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                ChartRangePicker(selection: $viewModel.selectedRange)
                scopePicker
            }
        }
    }

    /// Which slice of the ledger the list shows. A brokerage's ledger only
    /// ever holds the deposits Cedar recorded — every scope but "All" would
    /// read zero — so it has none.
    @ViewBuilder
    var scopePicker: some View {
        if !viewModel.isMarketValued {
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

}

// MARK: - Bank check
// Reconcile used to sit in the controls row on every linked account, where
// it read as a routine action and said nothing about whether it was needed.
// Now it appears only when Cedar's balance and the bank's disagree, with the
// gap spelled out, and answers with what it did. A matching balance shows
// nothing — "all good" on every visit would be noise.

private extension AccountDetailView {
    func bankCheckNotice(_ check: AccountDetailViewModel.BankCheck) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            switch check.state {
            case .mismatch(let bank, let difference, let asOf):
                Image(systemName: "exclamationmark.circle")
                    .imageScale(.medium)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appWarning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(MoneyFormat.single(abs(difference), currency: viewModel.account.currency)) off from \(check.scope.institutionName)")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                    Text(mismatchDetail(bank: bank, asOf: asOf, institution: check.scope.institutionName))
                        .appCaptionStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: AppSpacing.md)
                reconcileAction(check.scope)
            case .reconciled(let detail):
                Image(systemName: "checkmark.circle")
                    .imageScale(.medium)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Matches \(check.scope.institutionName)")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                    Text(detail)
                        .appCaptionStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    func mismatchDetail(bank: Decimal, asOf: Date?, institution: String) -> String {
        let reported = MoneyFormat.single(bank, currency: viewModel.account.currency)
        var when = ""
        if let asOf {
            if Date().timeIntervalSince(asOf) < 60 {
                when = " just now"
            } else {
                let formatter = RelativeDateTimeFormatter()
                formatter.unitsStyle = .full
                when = " \(formatter.localizedString(for: asOf, relativeTo: Date()))"
            }
        }
        return "\(institution) reported \(reported)\(when). A transaction still on its way usually closes the gap at the next sync. If it doesn't, Reconcile matches the bank without changing your transactions."
    }

    @ViewBuilder
    func reconcileAction(_ scope: AccountDetailViewModel.ReconcileScope) -> some View {
        if viewModel.isReconciling {
            HStack(spacing: AppSpacing.xs) {
                ProgressView().controlSize(.small)
                Text("Reconciling…")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        } else {
            PillButton(icon: nil, label: "Reconcile", style: .secondary) {
                pendingReconcile = scope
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
                TransactionList(transactions: viewModel.displayedTransactions) { txn in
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
                                : nil,
                            showsDate: false
                        )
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
        if viewModel.isMarketValued {
            return "No deposits recorded yet. When money moves in from your bank, mark that payment as a transfer into this account — or add a “Transfer to account” rule — and it shows up here. The balance above follows the market either way."
        }
        return switch viewModel.scope {
        case .all:       "No transactions on this account yet."
        case .regular:   "No spending or income on this account yet."
        case .inflows:   "No money has come into this account yet."
        case .outflows:  "No money has left this account yet."
        case .transfers: "No transfers touch this account."
        }
    }
}

// MARK: - Holdings

private extension AccountDetailView {
    /// Column widths shared by the header row and every position row, so
    /// figures line up down the list.
    /// Quantity × price rides under the name rather than in a column of
    /// its own, so the name keeps room at the default window width.
    enum HoldingColumn {
        static let value: CGFloat = 110
        static let gain: CGFloat = 160
        static let weight: CGFloat = 110
    }

    var holdingsSection: some View {
        let summary = viewModel.holdingsSummary
        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                Text("Holdings")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appOnSurface)
                Text("\(viewModel.holdings.holdings.count)")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Spacer(minLength: AppSpacing.md)
                if let gain = summary.gain {
                    Text("\(gain.label) all time")
                        .appLabelStyle()
                        .monospacedDigit()
                        .foregroundStyle(gain.isPositive ? Color.appPrimary : Color.appOnSecondaryContainer)
                }
                if let asOf = summary.asOf {
                    Text(asOf)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }

            VStack(spacing: 0) {
                holdingsHeaderRow
                ForEach(viewModel.holdingDisplays) { holding in
                    holdingRow(holding)
                }
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm)
            .background(Color.appSurfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        }
    }

    var holdingsHeaderRow: some View {
        HStack(spacing: AppSpacing.md) {
            Text("Holding").frame(maxWidth: .infinity, alignment: .leading)
            Text("Value").frame(width: HoldingColumn.value, alignment: .trailing)
            Text("Gain").frame(width: HoldingColumn.gain, alignment: .trailing)
            Text("Weight").frame(width: HoldingColumn.weight, alignment: .trailing)
        }
        .appLabelStyle()
        .foregroundStyle(Color.appOnSurfaceVariant)
        .lineLimit(1)
        .padding(.vertical, AppSpacing.sm)
    }

    func holdingRow(_ holding: AccountDetailViewModel.HoldingDisplay) -> some View {
        HStack(spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(holding.symbol)
                    .font(.appBody)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.appOnSurface)
                    .lineLimit(1)
                // The name gives way first; quantity × price always reads
                // whole — it's the figure, the name is context.
                HStack(spacing: AppSpacing.xs) {
                    if let name = holding.name {
                        Text(name)
                            .lineLimit(1)
                        Text("·").opacity(0.5)
                    }
                    Text(holding.quantityLine ?? "Cash")
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
                .font(.appCaption)
                .foregroundStyle(Color.appOnSurfaceVariant)
            }
            .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)

            Text(holding.value)
                .font(.appBody)
                .monospacedDigit()
                .foregroundStyle(Color.appOnSurface)
                .frame(width: HoldingColumn.value, alignment: .trailing)

            Group {
                if let gain = holding.gain {
                    Text(gain.label)
                        .foregroundStyle(gain.isPositive ? Color.appPrimary : Color.appOnSecondaryContainer)
                } else {
                    Text("—")
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
            .font(.appBody)
            .monospacedDigit()
            .lineLimit(1)
            .frame(width: HoldingColumn.gain, alignment: .trailing)

            HStack(spacing: AppSpacing.xs) {
                WeightBar(fraction: holding.weight)
                Text(holding.weightLabel)
                    .appLabelStyle()
                    .monospacedDigit()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(width: 44, alignment: .trailing)
            }
            .frame(width: HoldingColumn.weight, alignment: .trailing)
        }
        .padding(.vertical, AppSpacing.sm)
    }
}

// MARK: - Preview

#Preview("AccountDetailView") {
    NavigationStack {
        AccountDetailView(viewModel: .preview)
    }
    .frame(width: 900, height: 700)
}

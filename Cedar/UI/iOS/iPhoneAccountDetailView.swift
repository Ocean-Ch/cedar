#if os(iOS)
import SwiftUI

// MARK: - iPhoneAccountDetailView
// One account's ledger, pushed from a Holdings row. The row's vocabulary
// expanded to a page: balance hero with its period delta, the in/out chips,
// a full-width sparkline, then the transactions. Layout (top → bottom):
//
//   1. Navigation bar — inline account name; "⋯" → Edit.
//   2. Header — type tag, balance in the display serif, delta pill, flow
//      chips, sparkline for the selected range.
//   2a. Brokerages only: holdings — position, value, gain against cost
//      basis, share of the account.
//   3. Range pills (govern the header) and a scope menu (governs the list).
//   4. Rows — swipe to delete, tap to edit, long-press for the full set.
//      Infinite scroll instead of a Load More button.

struct iPhoneAccountDetailView: View {
    // Owned here: the destination closure that builds this view runs on
    // every re-render of the Holdings stack, so a plain property would hand
    // us a fresh, empty ViewModel each time.
    @State private var viewModel: AccountDetailViewModel
    var onEdit: () -> Void

    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?

    init(viewModel: AccountDetailViewModel, onEdit: @escaping () -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onEdit = onEdit
    }

    var body: some View {
        List {
            headerSection
            if !viewModel.holdings.holdings.isEmpty {
                holdingsSection
            }
            controlsSection
            rowsSection
            loadMoreSection
        }
        .listStyle(.plain)
        .listRowSpacing(0)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .background(Color.appSurface)
        .navigationTitle(viewModel.account.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(action: onEdit) { Label("Edit Account", systemImage: "pencil") }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
        .onAppear { viewModel.load() }
        .refreshable { viewModel.load() }
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeEditViewModel(for: txn))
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
    }
}

// MARK: - Header

private extension iPhoneAccountDetailView {
    var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: viewModel.account.type.sfSymbol)
                        .imageScale(.small)
                        .fontWeight(.thin)
                    Text(viewModel.account.type.formDisplayName)
                        .appLabelStyle()
                }
                .foregroundStyle(Color.appOnSurfaceVariant)

                MoneyAmountText(
                    parts: [MoneyFormat.singleParts(viewModel.liveBalance, currency: viewModel.account.currency)],
                    numeralFont: .appDisplayLg,
                    prefixFont: .appHeadlineSm,
                    numeralColor: .appOnSurface,
                    prefixColor: .appOnSurfaceVariant
                )
                .lineLimit(1)
                .minimumScaleFactor(0.5)

                if let delta = viewModel.headerDisplay.delta {
                    DeltaPill(
                        label: delta.label,
                        context: viewModel.selectedRange.contextLabel,
                        isPositive: delta.isPositive
                    )
                }

                flowChips

                if viewModel.sparklinePoints.count >= 2 {
                    AccountSparkline(points: viewModel.sparklinePoints)
                        .frame(height: 56)
                        .frame(maxWidth: .infinity)
                        .padding(.top, AppSpacing.xs)
                }
            }
            .padding(.top, AppSpacing.sm)
            .iPhoneListSection()
        }
    }

    /// IN / OUT / transfer chips with the card's per-type semantics: cash
    /// reads in/out, credit reads paid/charged, investments show nothing.
    @ViewBuilder
    var flowChips: some View {
        let d = viewModel.headerDisplay
        let (posLabel, posArrow, negLabel, negArrow): (String, String, String, String) = {
            switch viewModel.account.type {
            case .credit: return ("paid", "arrow.down.right", "charged", "arrow.up.right")
            default:      return ("in", "arrow.up.right", "out", "arrow.down.right")
            }
        }()
        if viewModel.account.type != .investment {
            WrapLayout(spacing: AppSpacing.sm) {
                if let inflow = d.inflow {
                    FlowChip(amount: inflow, label: posLabel, arrow: posArrow, arrowTint: Color.appPrimary.opacity(0.7))
                }
                if let outflow = d.outflow {
                    FlowChip(amount: outflow, label: negLabel, arrow: negArrow, arrowTint: Color.appOnSecondaryContainer.opacity(0.7))
                }
                if let transfersIn = d.transfersIn {
                    FlowChip(amount: transfersIn, label: "in", arrow: "arrow.left.arrow.right", arrowTint: Color.appOnSurfaceVariant.opacity(0.6))
                }
                if let transfersOut = d.transfersOut {
                    FlowChip(amount: transfersOut, label: "out", arrow: "arrow.left.arrow.right", arrowTint: Color.appOnSurfaceVariant.opacity(0.6))
                }
            }
        }
    }
}

// MARK: - Holdings

private extension iPhoneAccountDetailView {
    var holdingsSection: some View {
        let summary = viewModel.holdingsSummary
        return Section {
            ForEach(Array(viewModel.holdingDisplays.enumerated()), id: \.element.id) { index, holding in
                holdingRow(holding)
                    .iPhoneListRow(.init(index: index, count: viewModel.holdingDisplays.count))
            }
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                Text("Holdings")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appOnSurface)
                Text("\(viewModel.holdings.holdings.count)")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Spacer(minLength: AppSpacing.sm)
                if let gain = summary.gain {
                    Text(gain.label)
                        .appLabelStyle()
                        .monospacedDigit()
                        .foregroundStyle(gain.isPositive ? Color.appPrimary : Color.appOnSecondaryContainer)
                }
            }
            .textCase(nil)
            .padding(.top, AppSpacing.md)
        } footer: {
            if let asOf = summary.asOf {
                Text(asOf)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        }
    }

    /// Two lines: what it is and what it's worth, then how much of it and
    /// how it's done — weight as a thin bar along the bottom.
    func holdingRow(_ holding: AccountDetailViewModel.HoldingDisplay) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                Text(holding.symbol)
                    .font(.appBody)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.appOnSurface)
                    .lineLimit(1)
                Spacer(minLength: AppSpacing.sm)
                Text(holding.value)
                    .font(.appBody)
                    .monospacedDigit()
                    .foregroundStyle(Color.appOnSurface)
            }
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                Text(holding.name ?? holding.quantityLine ?? "Cash")
                    .font(.appCaption)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .lineLimit(1)
                Spacer(minLength: AppSpacing.sm)
                if let gain = holding.gain {
                    Text(gain.label)
                        .appLabelStyle()
                        .monospacedDigit()
                        .foregroundStyle(gain.isPositive ? Color.appPrimary : Color.appOnSecondaryContainer)
                        .lineLimit(1)
                }
            }
            HStack(spacing: AppSpacing.sm) {
                if holding.name != nil, let quantity = holding.quantityLine {
                    Text(quantity)
                        .appLabelStyle()
                        .monospacedDigit()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .lineLimit(1)
                }
                WeightBar(fraction: holding.weight)
                Text(holding.weightLabel)
                    .appLabelStyle()
                    .monospacedDigit()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        }
        .padding(AppSpacing.md)
    }
}

// MARK: - Controls

private extension iPhoneAccountDetailView {
    var controlsSection: some View {
        Section {
            VStack(spacing: AppSpacing.md) {
                SegmentedPillPicker(
                    segments: ChartRange.allCases.map { .init(label: $0.label, value: $0) },
                    selection: Binding(
                        get: { viewModel.selectedRange },
                        set: { viewModel.selectedRange = $0 }
                    )
                )
                HStack {
                    // A brokerage's ledger is only recorded deposits — no
                    // scopes to choose between.
                    if !viewModel.isMarketValued {
                        scopeMenu
                    }
                    Spacer()
                    Text(viewModel.totalCount == 1 ? "1 entry" : "\(viewModel.totalCount) entries")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
            .iPhoneListSection(bottom: AppSpacing.xs)
        }
    }

    var scopeMenu: some View {
        FilterPillMenu(label: scopeLabel(viewModel.scope), isActive: viewModel.scope != .all) {
            Picker("Show", selection: Binding(
                get: { viewModel.scope },
                set: { viewModel.scope = $0 }
            )) {
                Text("All (\(viewModel.allCount))").tag(AccountDetailViewModel.Scope.all)
                Text("Transactions (\(viewModel.regularCount))").tag(AccountDetailViewModel.Scope.regular)
                Text("Money in (\(viewModel.inflowCount))").tag(AccountDetailViewModel.Scope.inflows)
                Text("Money out (\(viewModel.outflowCount))").tag(AccountDetailViewModel.Scope.outflows)
                Text("Transfers (\(viewModel.transferCount))").tag(AccountDetailViewModel.Scope.transfers)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    func scopeLabel(_ scope: AccountDetailViewModel.Scope) -> String {
        switch scope {
        case .all:       "All entries"
        case .regular:   "Transactions"
        case .inflows:   "Money in"
        case .outflows:  "Money out"
        case .transfers: "Transfers"
        }
    }
}

// MARK: - Rows

private extension iPhoneAccountDetailView {
    @ViewBuilder
    var rowsSection: some View {
        if viewModel.displayedTransactions.isEmpty {
            Section {
                Text(emptyStateMessage)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, AppSpacing.xl)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        } else {
            Section {
                iPhoneLedgerRows(transactions: viewModel.displayedTransactions) { txn in
                    let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                    Button { editingTransaction = txn } label: {
                        TransactionRow(
                            transaction: txn,
                            currencyCode: viewModel.account.currency,
                            categoryName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: category?.color,
                            accountName: nil,
                            showsDate: false
                        )
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { pendingDelete = txn } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button { editingTransaction = txn } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(Color.appPrimary)
                    }
                    .contextMenu {
                        Button { editingTransaction = txn } label: { Label("Edit", systemImage: "pencil") }
                        if txn.transferPairId != nil {
                            Button { viewModel.unmarkTransfer(txn.id) } label: {
                                Label("Unmark Transfer", systemImage: "arrow.left.arrow.right")
                            }
                        }
                        Button(role: .destructive) { pendingDelete = txn } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
        }
    }

    @ViewBuilder
    var loadMoreSection: some View {
        if viewModel.hasMore {
            Section {
                HStack {
                    Spacer()
                    ProgressView().tint(Color.appOnSurfaceVariant)
                    Spacer()
                }
                .padding(.vertical, AppSpacing.md)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .onAppear { viewModel.loadMore() }
            }
        }
    }

    var emptyStateMessage: String {
        if viewModel.isMarketValued {
            return "No deposits recorded yet. Mark a payment from your bank as a transfer into this account and it shows up here. The balance above follows the market either way."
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
#endif

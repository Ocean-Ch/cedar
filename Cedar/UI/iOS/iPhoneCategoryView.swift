#if os(iOS)
import SwiftUI

// MARK: - iPhoneCategoryView
// One category for one month: what it came to, how that sits against its
// budget, and the transactions it's made of. The one place all three are
// together, so a tapped figure is explained and can be put right without
// going anywhere else. Layout (top → bottom):
//
//   1. Navigation bar — the category's name; "⋯" → budget and category edits.
//   2. The period's total in the display serif, and the budget meter with
//      what's left (or "Set a budget" when there's none).
//   3. Month / All time.
//   4. Rows by day — tap to edit, swipe or long-press to move or remove.

struct iPhoneCategoryView: View {
    // Owned here: the destination closure that builds this view re-runs with
    // its stack, and a plain property would be a fresh, empty model each time.
    @State private var viewModel: CategoryTransactionsViewModel
    /// Nil for system categories, whose name and icon are fixed.
    var onEditCategory: (() -> Void)?

    @State private var editingTransaction: Transaction?
    @State private var showBudgetForm = false

    init(viewModel: CategoryTransactionsViewModel, onEditCategory: (() -> Void)? = nil) {
        _viewModel = State(initialValue: viewModel)
        self.onEditCategory = onEditCategory
    }

    private var isExpense: Bool { viewModel.category.kind == .expense }

    var body: some View {
        List {
            Section {
                header
                    .padding(.top, AppSpacing.sm)
                    .iPhoneListSection(bottom: AppSpacing.md)
                if let periodLabel = viewModel.periodLabel {
                    periodPicker(periodLabel)
                        .iPhoneListSection(bottom: 0)
                }
            }
            rows
        }
        .listStyle(.plain)
        .listRowSpacing(0)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .background(Color.appSurface)
        .iPhoneSoftEdge()
        .navigationTitle(viewModel.category.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isExpense || onEditCategory != nil {
                ToolbarItem(placement: .primaryAction) { moreMenu }
            }
        }
        .overlay(alignment: .bottom) { undoNotice }
        .animation(.snappy(duration: 0.3, extraBounce: 0), value: viewModel.pendingRemoval)
        .onAppear { viewModel.load() }
        .refreshable { viewModel.load() }
        .onChange(of: viewModel.showsAllTime) { _, _ in viewModel.load() }
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeEditViewModel(for: txn))
        }
        .sheet(isPresented: $showBudgetForm, onDismiss: { viewModel.load() }) {
            NewBudgetView(viewModel: viewModel.makeBudgetViewModel())
        }
    }

    private var moreMenu: some View {
        Menu {
            if isExpense {
                Button { showBudgetForm = true } label: {
                    Label(viewModel.budget == nil ? "Set Budget" : "Edit Budget", systemImage: "gauge.with.needle")
                }
            }
            if let onEditCategory {
                Button(action: onEditCategory) { Label("Edit Category", systemImage: "pencil") }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
    }
}

// MARK: - Header

private extension iPhoneCategoryView {
    var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(isExpense ? "Spent" : "Received")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                MoneyAmountText(
                    parts: viewModel.totalParts,
                    numeralFont: .appDisplayLg,
                    prefixFont: .appHeadlineSm,
                    numeralColor: .appOnSurface,
                    prefixColor: .appOnSurfaceVariant
                )
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
            if isExpense, !viewModel.showsAllTime {
                if let pace = viewModel.budgetPace {
                    Button { showBudgetForm = true } label: { budgetBlock(pace) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edits the budget")
                } else if viewModel.budget == nil {
                    PillButton(label: "Set a budget", style: .secondary) { showBudgetForm = true }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func budgetBlock(_ pace: BudgetPace) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            BudgetMeter(pace: pace, labelsTick: true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    budgetHeadline(pace)
                    Spacer(minLength: AppSpacing.md)
                    budgetAdvice(pace)
                }
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    budgetHeadline(pace)
                    budgetAdvice(pace)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    func budgetHeadline(_ pace: BudgetPace) -> some View {
        // "US$90 over the US$100 budget" / "US$51 left of the US$300 budget"
        let isLeft = pace.state != .over && pace.daysLeft > 0
        return Text("\(pace.headline) \(isLeft ? "of the" : "the") \(BudgetPace.money(pace.limit)) \(budgetName)")
            .font(.appBody)
            .foregroundStyle(pace.state.textTint)
            .monospacedDigit()
    }

    /// Says so when the budget's window isn't the month on screen.
    var budgetName: String {
        switch viewModel.budget?.period {
        case .weekly: return "weekly budget"
        case .custom:
            guard let end = viewModel.budget?.endDate else { return "budget" }
            return "budget to \(end.formatted(.dateTime.month(.abbreviated).day()))"
        case .monthly, nil: return "budget"
        }
    }

    @ViewBuilder
    func budgetAdvice(_ pace: BudgetPace) -> some View {
        if let perDay = pace.perDay, let days = pace.daysLeftLabel {
            Text(pace.daysLeft == 1 ? days : "\(BudgetPace.money(perDay)) a day · \(days)")
                .font(.appCaption)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
        }
    }

    func periodPicker(_ periodLabel: String) -> some View {
        HStack {
            SegmentedPillPicker<Bool>(
                segments: [
                    .init(label: periodLabel, value: false),
                    .init(label: "All time", value: true),
                ],
                selection: $viewModel.showsAllTime
            )
            Spacer(minLength: AppSpacing.sm)
            Text(viewModel.transactions.count == 1 ? "1 entry" : "\(viewModel.transactions.count) entries")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .lineLimit(1)
        }
    }
}

// MARK: - Rows

private extension iPhoneCategoryView {
    @ViewBuilder
    var rows: some View {
        if let message = viewModel.errorMessage {
            note(message)
        } else if viewModel.transactions.isEmpty {
            note(viewModel.emptyMessage)
        } else {
            Section {
                iPhoneLedgerRows(transactions: viewModel.transactions) { row(for: $0) }
            }
        }
    }

    func note(_ text: String) -> some View {
        Text(text)
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, AppSpacing.xl)
            .iPhoneListSection()
    }

    func row(for txn: Transaction) -> some View {
        Button { editingTransaction = txn } label: {
            // No category on the meta line — every row shares it; the
            // account is what tells them apart.
            TransactionRow(
                transaction: txn,
                currencyCode: viewModel.accountMap[txn.accountId]?.currency,
                categoryIcon: viewModel.category.icon,
                categoryColor: viewModel.category.color,
                accountName: viewModel.accountMap[txn.accountId]?.name,
                showsDate: false
            )
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { remove(txn) } label: { Label("Remove", systemImage: "tag.slash") }
                .tint(Color.appOnSurfaceVariant)
        }
        .contextMenu {
            Button { editingTransaction = txn } label: { Label("Edit", systemImage: "pencil") }
            Menu {
                ForEach(viewModel.otherCategories) { category in
                    Button(category.name, systemImage: category.icon) {
                        viewModel.move(txn, to: category.id)
                    }
                }
            } label: {
                Label("Move to Category", systemImage: "tag")
            }
            Button { remove(txn) } label: {
                Label("Remove from \(viewModel.category.name)", systemImage: "tag.slash")
            }
        }
    }

    func remove(_ txn: Transaction) {
        withAnimation(.snappy(duration: 0.25, extraBounce: 0)) { viewModel.removeFromCategory(txn) }
    }

    @ViewBuilder
    var undoNotice: some View {
        if let pending = viewModel.pendingRemoval {
            UndoToast(
                message: "Removed from \(viewModel.category.name)",
                onAction: {
                    withAnimation(.snappy(duration: 0.25, extraBounce: 0)) { viewModel.undoRemoval() }
                },
                onDismiss: { viewModel.dismissRemovalNotice() }
            )
            // Keyed per removal, so a second one restarts the countdown.
            .id(pending.transaction.id)
            .padding(.bottom, AppSpacing.lg)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
#endif

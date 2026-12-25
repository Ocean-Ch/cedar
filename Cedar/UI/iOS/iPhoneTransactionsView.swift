#if os(iOS)
import SwiftUI

// MARK: - iPhoneTransactionsView
// The ledger on the phone. Layout (top → bottom):
//
//   1. No page title (the tab bar names the screen); "+" logs a transaction.
//      Search lives in the navigation bar, scoped to merchants.
//   2. Filter chips in a horizontal rail: date, category, tag, and the
//      Uncategorized review toggle (only while something needs review).
//   3. In / Out for the active scope — only while a filter or a search
//      narrows the list; that's when "how much, in total?" is the question.
//   4. While reviewing: New / Seen buckets and Mark All as Seen.
//   5. Rows, one panel per day. The macOS hover actions become the iOS trio — tap to open,
//      swipe to edit or delete, long-press for the full action set (set
//      category, mark seen, mark as transfer, always-categorize rule).
//      Infinite scroll instead of a Load More button.

struct iPhoneTransactionsView: View {
    var viewModel: TransactionsViewModel
    var onNewTransaction: () -> Void

    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?
    @State private var pairingSource: Transaction?
    @State private var ruleEditorViewModel: RuleEditorViewModel?

    var body: some View {
        List {
            filterSection
            if hasActiveScope {
                summarySection
            }
            if viewModel.isReviewFilterActive {
                reviewSection
            }
            rowsSection
            loadMoreSection
        }
        .listStyle(.plain)
        .listRowSpacing(0)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .background(Color.appSurface)
        .iPhoneSoftEdge()
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: Binding(
                get: { viewModel.searchText },
                set: { viewModel.setSearchText($0) }
            ),
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: "Search merchants"
        )
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Transaction", systemImage: "plus", action: onNewTransaction)
            }
        }
        .onAppear { viewModel.load() }
        .refreshable { viewModel.load() }
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeEditViewModel(for: txn))
        }
        .sheet(item: $ruleEditorViewModel, onDismiss: { viewModel.load() }) { editor in
            RuleEditorView(viewModel: editor)
        }
        .sheet(item: $pairingSource) { source in
            iPhoneTransferPickerSheet(viewModel: viewModel, source: source)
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

// MARK: - Summary + filters

private extension iPhoneTransactionsView {
    /// Anything narrowing the list. Unfiltered, the strip could only say
    /// "all time", a figure nobody opens the ledger for.
    var hasActiveScope: Bool {
        viewModel.isDateFilterActive || viewModel.isCategoryFilterActive
            || viewModel.isTagFilterActive || viewModel.isReviewFilterActive
            || !viewModel.searchText.isEmpty
    }

    var summarySection: some View {
        Section {
            HStack(spacing: AppSpacing.sm) {
                StatCard(label: "In · \(viewModel.flowScopeLabel)",  value: viewModel.inflowTotal,  variant: .light)
                StatCard(label: "Out · \(viewModel.flowScopeLabel)", value: viewModel.outflowTotal, variant: .light)
            }
            .padding(.top, AppSpacing.xs)
            .iPhoneListSection(bottom: AppSpacing.xs)
        }
    }

    var filterSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppSpacing.sm) {
                    FilterPillMenu(label: viewModel.dateFilterLabel, isActive: viewModel.isDateFilterActive) {
                        dateFilterPicker
                    }
                    FilterPillMenu(label: viewModel.categoryFilterLabel, isActive: viewModel.isCategoryFilterActive) {
                        categoryFilterPicker
                    }
                    FilterPillMenu(label: viewModel.tagFilterLabel, isActive: viewModel.isTagFilterActive) {
                        tagFilterPicker
                    }
                    if viewModel.isReviewFilterActive || viewModel.uncategorizedCount > 0 {
                        FilterPill(
                            label: "Uncategorized (\(viewModel.uncategorizedCount))",
                            isActive: viewModel.isReviewFilterActive,
                            showsChevron: false,
                            action: { viewModel.toggleReviewFilter() }
                        )
                    }
                }
                .padding(.horizontal, iPhoneLayout.margin)
            }
            // The rail bleeds to the screen edges so chips can scroll under
            // the margin; the inset is applied inside instead.
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: AppSpacing.sm, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    var reviewSection: some View {
        Section {
            HStack(spacing: AppSpacing.md) {
                SegmentedPillPicker(
                    segments: [
                        .init(label: "New (\(viewModel.unseenCount))", value: .unseen),
                        .init(label: "Seen (\(viewModel.seenCount))",  value: .seen),
                    ],
                    selection: Binding(
                        get: { viewModel.reviewSegment },
                        set: { viewModel.selectReviewSegment($0) }
                    )
                )
                Spacer(minLength: 0)
                if viewModel.reviewSegment == .unseen && viewModel.totalCount > 0 {
                    Button { viewModel.markAllSeen() } label: {
                        Label("All seen", systemImage: "eye")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
            }
            .iPhoneListSection()
        }
    }

    // Inline pickers so the current choice carries a checkmark; the nil tag is
    // the "clear filter" row at the top of each menu.

    var dateFilterPicker: some View {
        Picker("Date Range", selection: Binding(
            get: { viewModel.filterDateOption },
            set: { viewModel.selectDateFilter($0) }
        )) {
            Text("All Dates").tag(TransactionsViewModel.DateFilterOption?.none)
            ForEach(TransactionsViewModel.DateFilterOption.allCases, id: \.self) { option in
                Text(option.label).tag(Optional(option))
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    var categoryFilterPicker: some View {
        Picker("Category", selection: Binding(
            get: { viewModel.filterCategoryId },
            set: { viewModel.selectCategoryFilter($0) }
        )) {
            Text("All Categories").tag(UUID?.none)
            ForEach(viewModel.sortedCategories) { category in
                Text(category.name).tag(Optional(category.id))
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    @ViewBuilder
    var tagFilterPicker: some View {
        if viewModel.sortedTags.isEmpty {
            Text("No tags yet")
        } else {
            Picker("Tag", selection: Binding(
                get: { viewModel.filterTagId },
                set: { viewModel.selectTagFilter($0) }
            )) {
                Text("All Tags").tag(UUID?.none)
                ForEach(viewModel.sortedTags) { tag in
                    Text(tag.name).tag(Optional(tag.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }
}

// MARK: - Rows

private extension iPhoneTransactionsView {
    @ViewBuilder
    var rowsSection: some View {
        if viewModel.displayedTransactions.isEmpty {
            Section {
                Text(emptyStateMessage)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, AppSpacing.xl)
                    .iPhoneListSection()
            }
        } else {
            Section {
                iPhoneLedgerRows(transactions: viewModel.displayedTransactions) { txn in
                    row(for: txn)
                }
            }
        }
    }

    var emptyStateMessage: String {
        guard viewModel.isReviewFilterActive else { return "No transactions found." }
        return viewModel.reviewSegment == .unseen
            ? "You're all caught up — no new uncategorized transactions."
            : "Nothing marked as seen."
    }

    func row(for txn: Transaction) -> some View {
        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
        let account = viewModel.accountMap[txn.accountId]
        let isReviewRow = txn.categoryId == nil && txn.transferPairId == nil

        // The whole row is one Button — the full-width tap target opens the
        // editor, and VoiceOver reads it as actionable.
        return Button {
            editingTransaction = txn
        } label: {
            TransactionRow(
                transaction: txn,
                currencyCode: account?.currency,
                categoryName: category?.name,
                categoryIcon: category?.icon,
                categoryColor: category?.color,
                accountName: account?.name,
                showsDate: false
            )
        }
        .buttonStyle(.plain)
        // Trailing swipe → destructive delete, behind the same confirmation
        // the macOS trash icon triggers (financial data doesn't delete on a slip).
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { pendingDelete = txn } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        // Leading swipe → edit; while reviewing, a second "Seen" action.
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { editingTransaction = txn } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(Color.appPrimary)
            if isReviewRow, txn.needsReview {
                Button { viewModel.markSeen(txn.id) } label: {
                    Label("Seen", systemImage: "eye")
                }
                .tint(Color.appOnSurfaceVariant)
            }
        }
        // Long-press → the full action set, discoverable without the gestures.
        .contextMenu {
            Button { editingTransaction = txn } label: { Label("Edit", systemImage: "pencil") }
            if txn.transferPairId == nil {
                Menu {
                    ForEach(viewModel.sortedCategories) { category in
                        Button(category.name) { viewModel.assignCategory(category.id, to: txn.id) }
                    }
                } label: {
                    Label("Set Category", systemImage: "tag")
                }
                if isReviewRow, txn.needsReview {
                    Button { viewModel.markSeen(txn.id) } label: { Label("Mark as Seen", systemImage: "eye") }
                }
                Button { ruleEditorViewModel = viewModel.makeRuleEditorViewModel(seed: txn) } label: {
                    Label("Always Categorize Like This…", systemImage: "arrow.triangle.branch")
                }
                Button { pairingSource = txn } label: {
                    Label("Mark as Transfer…", systemImage: "arrow.left.arrow.right")
                }
            } else {
                Button { viewModel.unmarkTransfer(txn.id) } label: {
                    Label("Unmark Transfer", systemImage: "arrow.left.arrow.right")
                }
            }
            Button(role: .destructive) { pendingDelete = txn } label: { Label("Delete", systemImage: "trash") }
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
                .iPhoneListSection()
                .onAppear { viewModel.loadMore() }
            }
        }
    }
}

// MARK: - Transfer pairing sheet
// Picker for the counter-leg of a manual transfer: nearby opposite-sign
// transactions in other accounts. Tapping one pairs them and dismisses.

private struct iPhoneTransferPickerSheet: View {
    var viewModel: TransactionsViewModel
    let source: Transaction
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let candidates = viewModel.transferCandidates(for: source)
        let destinations = viewModel.transferDestinations(for: source)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    Text("Pair “\(source.merchant)” (\(amountString(source))) with its matching leg in another account. Paired transfers are excluded from spending and income.")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)

                    if candidates.isEmpty {
                        Text(destinations.isEmpty
                             ? "No matching transaction found in another account within two weeks. If the money moved to an account Cedar doesn't track, there's no leg to pair here."
                             : "No matching transaction found in another account within two weeks.")
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        iPhoneRowGroup {
                            ForEach(candidates) { candidate in
                                Button {
                                    viewModel.markTransfer(source.id, candidate.id)
                                    dismiss()
                                } label: {
                                    HStack(spacing: AppSpacing.sm) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(candidate.merchant)
                                                .font(.appBody)
                                                .foregroundStyle(Color.appOnSurface)
                                                .lineLimit(1)
                                            Text("\(viewModel.accountMap[candidate.accountId]?.name ?? "—") · \(candidate.date.formatted(.dateTime.month(.abbreviated).day()))")
                                                .appLabelStyle()
                                                .foregroundStyle(Color.appOnSurfaceVariant)
                                        }
                                        Spacer(minLength: AppSpacing.sm)
                                        Text(amountString(candidate))
                                            .font(.appBody)
                                            .monospacedDigit()
                                            .foregroundStyle(candidate.amount > 0 ? Color.appPrimary : Color.appOnSurface)
                                    }
                                    .padding(AppSpacing.md)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !destinations.isEmpty {
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            Text("Or moved into an account that doesn’t report deposits")
                                .appLabelStyle()
                                .foregroundStyle(Color.appOnSurfaceVariant)
                            iPhoneRowGroup {
                                ForEach(destinations) { account in
                                    Button {
                                        viewModel.markTransfer(source.id, toAccount: account.id)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: AppSpacing.sm) {
                                            Image(systemName: account.type.sfSymbol)
                                                .foregroundStyle(Color.appPrimary)
                                            Text(account.name)
                                                .font(.appBody)
                                                .foregroundStyle(Color.appOnSurface)
                                                .lineLimit(1)
                                            Spacer(minLength: AppSpacing.sm)
                                            Image(systemName: "chevron.right")
                                                .foregroundStyle(Color.appOnSurfaceVariant)
                                        }
                                        .padding(AppSpacing.md)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Text("These accounts — a brokerage, say — never send Cedar the money arriving, so Cedar records it for you. Their balance still comes from the institution.")
                                .appCaptionStyle()
                                .foregroundStyle(Color.appOnSurfaceVariant)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(iPhoneLayout.margin)
            }
            .background(Color.appSurface)
            .navigationTitle("Mark as Transfer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .tint(Color.appPrimary)
    }

    /// Amount in the transaction's own account currency, with an explicit sign.
    func amountString(_ txn: Transaction) -> String {
        let currency = viewModel.accountMap[txn.accountId]?.currency ?? AppPreferences.displayCurrencyCode
        let magnitude = abs(NSDecimalNumber(decimal: txn.amount).doubleValue)
            .formatted(.currency(code: currency))
        return (txn.amount < 0 ? "−" : "+") + magnitude
    }
}
#endif

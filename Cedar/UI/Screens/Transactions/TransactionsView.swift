import SwiftUI

// MARK: - TransactionsView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. "Transactions" serif headline + In/Out StatCards scoped to the active
//      filters (their labels mirror the filter pills, "All Time" unfiltered)
//   2. Filter pill row + search + transaction count
//   3. Table header + TransactionRow list
//   4. "Load More Entries" pagination button

struct TransactionsView: View {
    @State private var viewModel: TransactionsViewModel
    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?
    @State private var pairingSource: Transaction?
    @State private var ruleEditorViewModel: RuleEditorViewModel?
    @FocusState private var searchFocused: Bool

    init(viewModel: TransactionsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                topSection
                filterRow
                if viewModel.isReviewFilterActive {
                    reviewBar
                }
                transactionTable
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

            // The cards sum the *filtered* slice, and their labels repeat the
            // active filter names so that scope is legible on the card itself
            // — "IN · THIS MONTH · DINING" — not something the user must infer.
            HStack(spacing: AppSpacing.md) {
                StatCard(label: "In · \(viewModel.flowScopeLabel)",  value: viewModel.inflowTotal,  variant: .dark)
                StatCard(label: "Out · \(viewModel.flowScopeLabel)", value: viewModel.outflowTotal, variant: .dark)
            }
            .frame(maxWidth: 640, alignment: .leading)
        }
    }
}

// MARK: - Filter row

private extension TransactionsView {
    /// One line when there's room; otherwise search and the count drop to
    /// a second line rather than squeezing the pills.
    var filterRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AppSpacing.sm) {
                filterPills
                Spacer(minLength: AppSpacing.md)
                searchField
                transactionCount
            }
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                HStack(spacing: AppSpacing.sm) { filterPills }
                HStack(spacing: AppSpacing.sm) {
                    searchField
                    Spacer(minLength: AppSpacing.md)
                    transactionCount
                }
            }
        }
    }

    @ViewBuilder
    var filterPills: some View {
        FilterPillMenu(label: viewModel.dateFilterLabel, isActive: viewModel.isDateFilterActive) {
            dateFilterPicker
        }
        FilterPillMenu(label: viewModel.categoryFilterLabel, isActive: viewModel.isCategoryFilterActive) {
            categoryFilterPicker
        }
        FilterPillMenu(label: viewModel.tagFilterLabel, isActive: viewModel.isTagFilterActive) {
            tagFilterPicker
        }

        // The review entry point: every uncategorized, non-transfer row.
        // Hidden while there's nothing uncategorized; kept visible while
        // active (even at zero) so it can still be toggled off.
        if viewModel.isReviewFilterActive || viewModel.uncategorizedCount > 0 {
            FilterPill(
                label: "Uncategorized (\(viewModel.uncategorizedCount))",
                isActive: viewModel.isReviewFilterActive,
                showsChevron: false,
                action: { viewModel.toggleReviewFilter() }
            )
        }
    }

    var transactionCount: some View {
        Text("Showing \(viewModel.totalCount) Transactions")
            .appLabelStyle()
            .foregroundStyle(Color.appOnSurfaceVariant)
            .lineLimit(1)
            .fixedSize()
    }

    /// Live merchant search, styled as a wide sibling of the filter pills:
    /// ghost with the outline border while empty, filled while active.
    var searchField: some View {
        PickerSearchRow(
            query: Binding(
                get: { viewModel.searchText },
                set: { viewModel.setSearchText($0) }
            ),
            focused: $searchFocused,
            placeholder: "Search merchants",
            onSubmit: {}
        )
        .frame(width: 220)
        .background(
            viewModel.searchText.isEmpty ? Color.clear : Color.appSurfaceContainerHigh
        )
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.full))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.full)
                .stroke(
                    viewModel.searchText.isEmpty
                        ? Color.appOutlineVariant.opacity(0.2)
                        : Color.clear,
                    lineWidth: 1
                )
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

// MARK: - Review bar
// Shown only while the Uncategorized filter is on: the two buckets (New —
// the user hasn't looked yet; Seen — acknowledged, deliberately left
// uncategorized) plus bulk-acknowledge for the New bucket.

private extension TransactionsView {
    var reviewBar: some View {
        HStack(spacing: AppSpacing.md) {
            SegmentedPillPicker(
                segments: [
                    .init(label: "New (\(viewModel.unseenCount))",   value: .unseen),
                    .init(label: "Seen (\(viewModel.seenCount))",    value: .seen),
                ],
                selection: Binding(
                    get: { viewModel.reviewSegment },
                    set: { viewModel.selectReviewSegment($0) }
                )
            )

            Spacer()

            if viewModel.reviewSegment == .unseen && viewModel.totalCount > 0 {
                PillButton(icon: "eye", label: "Mark All as Seen", style: .secondary) {
                    viewModel.markAllSeen()
                }
            }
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
                Text(emptyStateMessage)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(AppSpacing.md)
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.displayedTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        let account = viewModel.accountMap[txn.accountId]
                        HStack(spacing: AppSpacing.sm) {
                            TransactionRow(
                                transaction: txn,
                                currencyCode: account?.currency,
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
                            if viewModel.isReviewFilterActive, txn.categoryId == nil, txn.transferPairId == nil {
                                reviewRowActions(txn)
                            }
                        }
                        .padding(.horizontal, AppSpacing.md)
                        .contextMenu {
                            if txn.transferPairId == nil {
                                categoryPickerMenu(for: txn)
                                if txn.needsReview, txn.categoryId == nil {
                                    Button {
                                        viewModel.markSeen(txn.id)
                                    } label: {
                                        Label("Mark as Seen", systemImage: "eye")
                                    }
                                }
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

// MARK: - Review row actions
// One-tap resolution controls, shown per uncategorized row while the
// Uncategorized filter is on: pick a category directly (stamps `manual`), or
// — for rows in the New bucket — mark as seen (acknowledge without
// categorizing; legitimately nothing to budget).

private extension TransactionsView {
    var emptyStateMessage: String {
        guard viewModel.isReviewFilterActive else { return "No transactions found." }
        return viewModel.reviewSegment == .unseen
            ? "You're all caught up — no new uncategorized transactions."
            : "Nothing marked as seen."
    }

    func reviewRowActions(_ txn: Transaction) -> some View {
        HStack(spacing: AppSpacing.xs) {
            Menu {
                categoryButtons(for: txn)
            } label: {
                Image(systemName: "tag")
                    .imageScale(.small)
                    .fontWeight(.regular)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(width: 28, height: 28)
                    .background(Color.appSurfaceContainerHigh.opacity(0.7))
                    .clipShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Set category")

            if txn.needsReview {
                reviewActionButton(
                    systemImage: "eye",
                    tint: Color.appOnSurfaceVariant,
                    label: "Mark as seen"
                ) {
                    viewModel.markSeen(txn.id)
                }
            }
        }
    }

    func reviewActionButton(
        systemImage: String,
        tint: Color,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .imageScale(.small)
                .fontWeight(.regular)
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Color.appSurfaceContainerHigh.opacity(0.7))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    /// Context-menu flavor of the category picker.
    func categoryPickerMenu(for txn: Transaction) -> some View {
        Menu {
            categoryButtons(for: txn)
        } label: {
            Label("Set Category", systemImage: "tag")
        }
    }

    /// Shared list of category choices (alphabetical); selecting one is direct
    /// user intent — `manual` provenance, review flag cleared.
    func categoryButtons(for txn: Transaction) -> some View {
        ForEach(viewModel.sortedCategories) { category in
            Button(category.name) {
                viewModel.assignCategory(category.id, to: txn.id)
            }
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
        let destinations = viewModel.transferDestinations(for: source)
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
                Text(destinations.isEmpty
                     ? "No matching transaction found in another account within two weeks. If the money moved to an account Cedar doesn't track, there's no leg to pair here."
                     : "No matching transaction found in another account within two weeks.")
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

            if !destinations.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("Or moved into an account that doesn’t report deposits")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                    ScrollView {
                        VStack(spacing: AppSpacing.xs) {
                            ForEach(destinations) { account in
                                Button {
                                    viewModel.markTransfer(source.id, toAccount: account.id)
                                    pairingSource = nil
                                } label: {
                                    destinationRow(account)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                    Text("These accounts — a brokerage, say — never send Cedar the money arriving, so Cedar records it for you. Their balance still comes from the institution.")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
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

    func destinationRow(_ account: Account) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: account.type.sfSymbol)
                .foregroundStyle(Color.appPrimary)
            Text(account.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)
            Spacer(minLength: AppSpacing.sm)
            Image(systemName: "arrow.right")
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        .contentShape(Rectangle())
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

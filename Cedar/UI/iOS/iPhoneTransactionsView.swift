#if os(iOS)
import SwiftUI

// MARK: - iPhoneTransactionsView
// The reference adaptation of Cedar's macOS hover-reveal row actions to touch,
// and the heart of this iOS prototype.
//
// It reuses the *same* `TransactionRow` component as macOS — its `.onHover`
// simply never fires under a finger — and layers the iOS-standard action trio
// on top, so the row looks identical across platforms while the interaction
// model matches each one's input:
//
//   • Trailing swipe → Delete (destructive). Lands on the same trailing edge
//     the macOS hover icons occupy, so the spatial memory carries over.
//   • Leading swipe  → Edit.
//   • Tap the row    → open the edit sheet. The whole 44pt+ row is the target;
//     on macOS the row isn't tappable (edit comes from the hover pencil), but
//     "tap the thing to open it" is the lowest-cognitive-load gesture on touch.
//   • Long-press     → a context menu mirroring the full action set, so the
//     actions stay discoverable for anyone who never learns the swipe gestures.
//
// This is the literal touch translation of the product principle "hover
// reveals, doesn't decorate": the resting list stays calm — no pinned chrome —
// and actions surface only on a deliberate gesture.

struct iPhoneTransactionsView: View {

    var viewModel: TransactionsViewModel
    /// Presents the global New Transaction sheet, owned by the shell so the CTA
    /// behaves identically from whichever tab it's invoked.
    var onNewTransaction: () -> Void

    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?

    var body: some View {
        List {
            headerSection
            transactionsSection
            loadMoreSection
        }
        .listStyle(.plain)
        .listRowSpacing(AppSpacing.sm)
        .scrollContentBackground(.hidden)
        .background(Color.appSurface)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                // Title + symbol: the toolbar renders the icon, VoiceOver the title.
                Button("New Transaction", systemImage: "plus", action: onNewTransaction)
            }
        }
        .onAppear { viewModel.load() }
        .refreshable { viewModel.load() }
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            // No fixed frame — the edit sheet fills the iPhone screen, unlike
            // the 1040pt-wide macOS modal.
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
            Text("\(txn.merchant) will be permanently removed.")
        }
    }

    // MARK: Header — serif title + the two summary stat cards, mirroring the
    // macOS screen's top section but stacked for a narrow canvas.

    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Text("Activity")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appOnSurface)

                HStack(spacing: AppSpacing.sm) {
                    StatCard(label: "In · \(viewModel.flowScopeLabel)",  value: viewModel.inflowTotal,  variant: .dark)
                    StatCard(label: "Out · \(viewModel.flowScopeLabel)", value: viewModel.outflowTotal, variant: .dark)
                }
            }
            .padding(.top, AppSpacing.sm)
            .listRowInsets(EdgeInsets(top: 0, leading: AppSpacing.md, bottom: AppSpacing.sm, trailing: AppSpacing.md))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    // MARK: Transaction rows

    @ViewBuilder
    private var transactionsSection: some View {
        if viewModel.displayedTransactions.isEmpty {
            Section {
                Text("No transactions yet.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, AppSpacing.xl)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        } else {
            Section {
                ForEach(viewModel.displayedTransactions) { txn in
                    row(for: txn)
                }
            }
        }
    }

    private func row(for txn: Transaction) -> some View {
        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
        let account = viewModel.accountMap[txn.accountId]

        // The whole row is one Button — the full-width tap target opens the
        // editor, and VoiceOver reads it as actionable (a bare tap gesture
        // wouldn't).
        return Button {
            editingTransaction = txn
        } label: {
            TransactionRow(
                transaction: txn,
                categoryName: category?.name,
                categoryIcon: category?.icon,
                categoryColor: category?.color,
                accountName: account?.name
            )
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 0, leading: AppSpacing.md, bottom: 0, trailing: AppSpacing.md))
        .listRowSeparator(.hidden)
        .listRowBackground(
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .fill(Color.appSurfaceContainerLowest)
        )
        // Trailing swipe → destructive delete, via the same confirmation the
        // macOS trash icon triggers (financial data doesn't delete on a slip).
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                pendingDelete = txn
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        // Leading swipe → edit.
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                editingTransaction = txn
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(Color.appPrimary)
        }
        // Long-press → the full action set, discoverable without the gestures.
        .contextMenu {
            Button {
                editingTransaction = txn
            } label: {
                Label("Edit", systemImage: "pencil")
            }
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

    // MARK: Pagination — mobile-idiomatic infinite scroll. The spinner loads the
    // next page as it scrolls into view instead of a "Load More" button tap.

    @ViewBuilder
    private var loadMoreSection: some View {
        if viewModel.hasMore {
            Section {
                HStack {
                    Spacer()
                    ProgressView()
                        .tint(Color.appOnSurfaceVariant)
                    Spacer()
                }
                .padding(.vertical, AppSpacing.md)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .onAppear { viewModel.loadMore() }
            }
        }
    }
}

// MARK: - Preview

#Preview("iPhone · Activity") {
    NavigationStack {
        iPhoneTransactionsView(viewModel: .preview, onNewTransaction: {})
    }
}
#endif

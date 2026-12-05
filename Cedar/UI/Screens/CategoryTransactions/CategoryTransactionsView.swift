import SwiftUI

// MARK: - CategoryTransactionsView
// Drill-in sheet for a category — from the Categories grid, the dashboard's
// Top Categories, or a budget: its transactions for the period the user was
// looking at (or all time), newest first. The one mutation offered here is removal —
// hover a row to evict it from the category (with a brief undo window).
// Everything else (re-categorizing, editing, transfer pairing) stays on the
// Transactions screen; this surface answers "what's actually in here?".

struct CategoryTransactionsView: View {
    @State private var viewModel: CategoryTransactionsViewModel

    @Environment(\.dismiss) private var dismiss

    init(viewModel: CategoryTransactionsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        // Desktop: a sized modal sheet. iPhone: pushed onto the Categories
        // stack, so it takes the page surface and the navigation bar.
        #if os(macOS)
        .frame(minWidth: 680, idealWidth: 720, minHeight: 520, idealHeight: 600)
        .background(Color.appSurfaceContainerLowest)
        #else
        .background(Color.appSurface)
        .navigationTitle(viewModel.category.name)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .overlay(alignment: .bottom) { undoNotice }
        .animation(.snappy(duration: 0.3, extraBounce: 0), value: viewModel.pendingRemoval)
        #if os(macOS)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        #endif
        .onAppear { viewModel.load() }
        .onChange(of: viewModel.showsAllTime) { _, _ in viewModel.load() }
    }

    /// Floats over the list's bottom edge after a removal: "Removed from
    /// <category>" with an Undo affordance, self-dismissing after a beat.
    @ViewBuilder
    private var undoNotice: some View {
        if let pending = viewModel.pendingRemoval {
            UndoToast(
                message: "Removed from \(viewModel.category.name)",
                onAction: {
                    withAnimation(.snappy(duration: 0.25, extraBounce: 0)) {
                        viewModel.undoRemoval()
                    }
                },
                onDismiss: { viewModel.dismissRemovalNotice() }
            )
            // Keyed per removal so a second eviction restarts the auto-dismiss
            // timer instead of inheriting the first one's countdown.
            .id(pending.transaction.id)
            .padding(.bottom, AppSpacing.lg)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - Header

private extension CategoryTransactionsView {
    var summaryLine: some View {
        Text("\(viewModel.countLabel) · \(viewModel.netTotalFormatted) net")
            .appLabelStyle()
            .foregroundStyle(Color.appOnSurfaceVariant)
    }

    @ViewBuilder
    var periodPicker: some View {
        if let periodLabel = viewModel.periodLabel {
            SegmentedPillPicker<Bool>(
                segments: [
                    .init(label: periodLabel, value: false),
                    .init(label: "All time", value: true),
                ],
                selection: $viewModel.showsAllTime
            )
        }
    }

    #if os(iOS)
    // Phone: the navigation bar carries the name, the summary line gets the
    // full width, and the period switch drops below it. Sharing one row with
    // the pill left the summary a column a few letters wide.
    var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(spacing: AppSpacing.md) {
                iconBadge
                summaryLine
                Spacer(minLength: 0)
            }
            periodPicker
        }
        .padding(.horizontal, iPhoneLayout.margin)
        .padding(.top, AppSpacing.md)
        .padding(.bottom, AppSpacing.sm)
    }
    #else
    var header: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            iconBadge

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(viewModel.category.name)
                    .font(.appHeadline)
                    .foregroundStyle(Color.appOnSurface)
                summaryLine
            }

            Spacer()

            periodPicker

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .imageScale(.medium)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.top, AppSpacing.lg)
        .padding(.bottom, AppSpacing.md)
    }
    #endif

    var iconBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .fill(Color.from(categoryColor: viewModel.category.color).opacity(0.15))
                .frame(width: 36, height: 36)
            Image(systemName: viewModel.category.icon)
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(Color.from(categoryColor: viewModel.category.color))
        }
    }
}

// MARK: - Content

private extension CategoryTransactionsView {
    @ViewBuilder
    var content: some View {
        if let message = viewModel.errorMessage {
            Spacer()
            Text(message)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .padding(AppSpacing.xl)
            Spacer()
        } else if viewModel.transactions.isEmpty {
            Spacer()
            Text(viewModel.emptyMessage)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .padding(AppSpacing.xl)
            Spacer()
        } else {
            ScrollView {
                // The sheet is the surface; the list inside it is the same
                // day-grouped list as everywhere else.
                TransactionList(transactions: viewModel.transactions) { txn in
                        // Category name is omitted from the meta line — every
                        // row here shares the sheet's category; the account
                        // name is the distinguishing context.
                        TransactionRow(
                            transaction: txn,
                            currencyCode: viewModel.accountMap[txn.accountId]?.currency,
                            categoryIcon: viewModel.category.icon,
                            categoryColor: viewModel.category.color,
                            accountName: viewModel.accountMap[txn.accountId]?.name,
                            onRemoveCategory: {
                                withAnimation(.snappy(duration: 0.25, extraBounce: 0)) {
                                    viewModel.removeFromCategory(txn)
                                }
                            },
                            showsDate: false
                        )
                }
                #if os(iOS)
                .padding(.horizontal, iPhoneLayout.margin)
                #else
                .padding(.horizontal, AppSpacing.md)
                #endif
                .padding(.bottom, AppSpacing.lg)
            }
        }
    }
}

// MARK: - Preview

#Preview("CategoryTransactionsView") {
    CategoryTransactionsView(viewModel: .preview)
}

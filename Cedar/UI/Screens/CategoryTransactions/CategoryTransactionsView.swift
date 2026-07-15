import SwiftUI

// MARK: - CategoryTransactionsView
// Drill-in sheet from the Categories grid: every transaction assigned to the
// tapped category, newest first. Deliberately read-only — categorizing,
// editing, and transfer pairing stay on the Transactions screen; this surface
// answers "what's actually in here?".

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
        .frame(minWidth: 680, idealWidth: 720, minHeight: 520, idealHeight: 600)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .onAppear { viewModel.load() }
    }
}

// MARK: - Header

private extension CategoryTransactionsView {
    var header: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            iconBadge

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(viewModel.category.name)
                    .font(.appHeadline)
                    .foregroundStyle(Color.appOnSurface)
                Text("\(viewModel.countLabel) · \(viewModel.netTotalFormatted) net")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            Spacer()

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
            Text("No transactions in this category yet.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .padding(AppSpacing.xl)
            Spacer()
        } else {
            ScrollView {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.transactions) { txn in
                        // Category name is omitted from the meta line — every
                        // row here shares the sheet's category; the account
                        // name is the distinguishing context.
                        TransactionRow(
                            transaction: txn,
                            currencyCode: viewModel.accountMap[txn.accountId]?.currency,
                            categoryIcon: viewModel.category.icon,
                            categoryColor: viewModel.category.color,
                            accountName: viewModel.accountMap[txn.accountId]?.name
                        )
                    }
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.bottom, AppSpacing.xl)
                .padding(.top, AppSpacing.sm)
            }
        }
    }
}

// MARK: - Preview

#Preview("CategoryTransactionsView") {
    CategoryTransactionsView(viewModel: .preview)
}

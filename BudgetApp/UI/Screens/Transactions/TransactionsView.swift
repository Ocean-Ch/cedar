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

                HStack(spacing: AppSpacing.sm) {
                    AppButton(label: "Export CSV",           variant: .secondary, action: {})
                    AppButton(label: "Generate PDF Report",  variant: .tertiary,  action: {})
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
                            accountName: account?.name
                        )
                        .padding(.horizontal, AppSpacing.md)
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

// MARK: - Preview

#Preview("TransactionsView") {
    TransactionsView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

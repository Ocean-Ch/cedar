import SwiftUI

// MARK: - AccountsView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. Accounts section — card grid or "No accounts yet." empty state + Add button
//   2. Transfers section — transfers between the user's own accounts, or "No transfers yet."

struct AccountsView: View {
    @State private var viewModel: AccountsViewModel
    @State private var editingAccount: Account?
    @State private var pendingDelete: Account?
    var onAddAccount: (() -> Void)?

    init(
        viewModel: AccountsViewModel,
        onAddAccount: (() -> Void)? = nil
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onAddAccount = onAddAccount
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                accountsSection
                transfersSection
            }
            .padding(AppSpacing.xl)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
        .sheet(item: $editingAccount, onDismiss: { viewModel.load() }) { account in
            EditAccountView(viewModel: viewModel.makeEditViewModel(for: account))
        }
        .alert(
            "Delete this account?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { account in
            Button("Delete", role: .destructive) {
                viewModel.deleteAccount(account.id)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { account in
            let count = viewModel.transactionCountMap[account.id] ?? 0
            if count == 0 {
                Text("\(account.name) will be permanently removed.")
            } else {
                Text("\(account.name) will be permanently removed along with \(count) transaction\(count == 1 ? "" : "s") tied to it. This cannot be undone.")
            }
        }
    }
}

// MARK: - Accounts Section

private extension AccountsView {
    var accountsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            Text("ACCOUNTS")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            if viewModel.hasAccounts {
                HStack(spacing: AppSpacing.md) {
                    ForEach(viewModel.accounts.prefix(3)) { account in
                        AccountCard(
                            account: account,
                            liveBalance: viewModel.balanceMap[account.id],
                            onEdit: { editingAccount = account },
                            onDelete: { pendingDelete = account }
                        )
                            .frame(maxWidth: .infinity)
                            .onTapGesture { editingAccount = account }
                    }
                    // Keep the 3-column rhythm stable when fewer accounts are present.
                    if viewModel.accounts.count < 3 {
                        ForEach(0 ..< (3 - viewModel.accounts.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            } else {
                emptyAccountsCard
            }

            Button {
                onAddAccount?()
            } label: {
                HStack(spacing: AppSpacing.sm) {
                    Image(systemName: "plus")
                        .imageScale(.small)
                        .fontWeight(.thin)
                    Text("Add Account")
                        .appLabelStyle()
                }
                .foregroundStyle(Color.appSecondary)
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.sm + 2)
                .background(Color.clear)
                .overlay {
                    RoundedRectangle(cornerRadius: AppRadius.full)
                        .stroke(Color.appSecondary.opacity(0.7), lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityLabel("Add Account")
        }
    }

    var emptyAccountsCard: some View {
        Text("No accounts yet.")
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .padding(AppSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appSurfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}

// MARK: - Transfers Section

private extension AccountsView {
    var transfersSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            SectionHeader(title: "Transfers")

            if viewModel.transfers.isEmpty {
                Text("No transfers yet.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(AppSpacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appSurfaceContainerLowest)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
            } else {
                VStack(spacing: 0) {
                    ForEach(viewModel.transfers) { txn in
                        let account = viewModel.accountMap[txn.accountId]
                        TransactionRow(
                            transaction: txn,
                            categoryName: nil,
                            categoryIcon: nil,
                            categoryColor: nil,
                            accountName: account?.name,
                            relativeTimestamp: viewModel.relativeTimestamp(for: txn)
                        )
                        .padding(.horizontal, AppSpacing.sm)
                    }
                }
                .background(Color.appSurfaceContainerLowest)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
            }
        }
    }
}

// MARK: - Preview

#Preview("AccountsView") {
    AccountsView(viewModel: .preview)
        .frame(width: 800, height: 700)
}

#Preview("AccountsView Empty") {
    AccountsView(viewModel: .emptyPreview)
        .frame(width: 800, height: 700)
}

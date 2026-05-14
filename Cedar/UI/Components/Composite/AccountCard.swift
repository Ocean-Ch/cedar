import SwiftUI

// MARK: - AccountCard
// Displays an account with type tag, masked number, balance, and budget usage bar.
// Pass nil for `account` to render the add-new variant (dashed border, centered +).
// When onEdit/onDelete are wired, hover reveals edit/delete icons in the top-right;
// the existing type tag nudges left to make room. See HoverRevealActions.

struct AccountCard: View {
    let account: Account?

    // Live balance for the account — should be computed by the ViewModel via
    // GetAccountBalanceUseCase. Falls back to the stored opening balance
    // when nil (used for previews and the add-new tile).
    var liveBalance: Decimal? = nil

    // Spend context provided by ViewModel — optional; bar hidden if nil.
    var budgetUsed: Double? = nil
    var budgetTotal: Double? = nil

    /// 30-day balance history, oldest → newest. When non-nil and non-empty,
    /// renders a slim sparkline beneath the balance to give the card a sense
    /// of trajectory. The Accounts screen passes this; other surfaces leave
    /// it nil.
    var sparklinePoints: [Double]? = nil

    // Optional row actions. When either is non-nil, hover reveals icon controls.
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    var body: some View {
        if let account {
            filledCard(account)
        } else {
            addNewCard
        }
    }

    // MARK: Filled card

    private func filledCard(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            // Type tag row — type tag slides left on hover; actions overlay on the trailing edge.
            HStack {
                accountTypeIcon(account.type)
                Spacer()
                Text(account.type.displayTag)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            .hoverActions(
                alignment: .trailing,
                onEdit: onEdit,
                onDelete: onDelete,
                editLabel: "Edit account",
                deleteLabel: "Delete account"
            )

            // Balance
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(account.name)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)

                Text((liveBalance ?? account.openingBalance).formatted(.currency(code: account.currency)))
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appOnSurface)
            }

            // 30-day balance sparkline — silhouette only, no axes.
            if let points = sparklinePoints, points.count >= 2 {
                AccountSparkline(points: points)
                    .frame(height: 36)
            }

            // Budget usage bar + label
            if let used = budgetUsed, let total = budgetTotal, total > 0 {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    BudgetProgressBar(spent: used, total: total)

                    let pct = Int((used / total) * 100)
                    Text("\(pct)% of monthly budget")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
        }
        .padding(AppSpacing.md)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .hoverActionContext()
    }

    // MARK: Add-new card

    private var addNewCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .stroke(
                    Color.appOutlineVariant.opacity(0.3),
                    style: StrokeStyle(lineWidth: 1, dash: [6, 4])
                )

            VStack(spacing: AppSpacing.sm) {
                Image(systemName: "plus")
                    .imageScale(.large)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
                Text("Add Account")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
            }
        }
        .frame(minHeight: 160)
    }

    // MARK: Helpers

    private func accountTypeIcon(_ type: AccountType) -> some View {
        Image(systemName: type.sfSymbol)
            .imageScale(.small)
            .fontWeight(.thin)
            .foregroundStyle(Color.appOnSurfaceVariant)
    }
}

// MARK: - AccountType display helpers

extension AccountType {
    var displayTag: String {
        switch self {
        case .chequing:  "DAILY"
        case .savings:   "GROWTH"
        case .investment:"MARKET"
        case .credit:    "CREDIT"
        case .cash:      "CASH"
        }
    }

    var sfSymbol: String {
        switch self {
        case .chequing:   "building.columns"
        case .savings:    "leaf"
        case .investment: "chart.line.uptrend.xyaxis"
        case .credit:     "creditcard"
        case .cash:       "banknote"
        }
    }
}

// MARK: - Preview

#Preview("AccountCard") {
    HStack(spacing: AppSpacing.md) {
        AccountCard(
            account: Account(id: UUID(), createdAt: .now, name: "Premier Checking",
                             type: .chequing, currency: "USD", openingBalance: 42850.00),
            budgetUsed: 27000,
            budgetTotal: 42000,
            onEdit: {},
            onDelete: {}
        )
        AccountCard(
            account: Account(id: UUID(), createdAt: .now, name: "High-Yield Reserve",
                             type: .savings, currency: "USD", openingBalance: 215400.12),
            budgetUsed: nil,
            budgetTotal: nil,
            onEdit: {},
            onDelete: {}
        )
        AccountCard(
            account: Account(id: UUID(), createdAt: .now, name: "Capital Brokerage",
                             type: .investment, currency: "USD", openingBalance: 1026252.30),
            budgetUsed: nil,
            budgetTotal: nil
        )
        AccountCard(account: nil)
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

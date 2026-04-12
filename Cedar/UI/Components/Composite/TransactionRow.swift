import SwiftUI

// MARK: - TransactionRow
// Displays a single transaction in list contexts (Dashboard, Transactions, Accounts screens).
// Layout: [icon badge] [description + meta] [date] [amount]
// Amount: primary color for income (+), onSurface for expenses.
// No divider — rows are separated by AppSpacing.sm gap in the parent list.

struct TransactionRow: View {
    let transaction: Transaction

    // Optional display context — pass category/account names resolved by the ViewModel.
    var categoryName: String?
    var categoryIcon: String?
    var categoryColor: String?
    var accountName: String?

    // Optional: show relative timestamp instead of plain date (e.g. "Today, 10:42 AM")
    var relativeTimestamp: String? = nil

    private var isIncome: Bool {
        transaction.amount > 0
    }

    private var formattedAmount: String {
        let value = NSDecimalNumber(decimal: transaction.amount).doubleValue
        let formatted = abs(value).formatted(.currency(code: "USD"))
        return isIncome ? "+\(formatted)" : "-\(formatted)"
    }

    private var formattedDate: String {
        if let relative = relativeTimestamp { return relative }
        return transaction.date.formatted(date: .abbreviated, time: .omitted)
    }

    private var iconColor: Color {
        if let hex = categoryColor { return Color(hex: hex) }
        return Color.appSurfaceContainerHigh
    }

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            // Category icon badge
            iconBadge

            // Description + secondary meta
            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.merchant)
                    .font(.appTitle)
                    .foregroundStyle(Color.appOnSurface)
                    .lineLimit(1)

                HStack(spacing: AppSpacing.xs) {
                    if let cat = categoryName {
                        Text(cat)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant)
                            .lineLimit(1)
                    }
                    if categoryName != nil, accountName != nil {
                        Text("·")
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
                    }
                    if let acc = accountName {
                        Text(acc)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            // Date
            Text(formattedDate)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)

            // Amount
            Text(formattedAmount)
                .font(.appTitle)
                .foregroundStyle(isIncome ? Color.appPrimary : Color.appOnSurface)
                .frame(minWidth: 120, alignment: .trailing)
        }
        .padding(.vertical, AppSpacing.sm)
    }

    private var iconBadge: some View {
        ZStack {
            Circle()
                .fill(iconColor.opacity(0.15))
                .frame(width: 36, height: 36)

            if let sym = categoryIcon {
                Image(systemName: sym)
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(iconColor)
            } else {
                Text(String(transaction.merchant.prefix(1)))
                    .font(.appLabel)
                    .tracking(0.55)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        }
    }
}

// MARK: - Preview

#Preview("TransactionRow") {
    let mockTxns: [(Transaction, String, String, String, String)] = [
        (
            Transaction(id: UUID(), createdAt: .now, accountId: UUID(), amount: -124.50,
                        date: Date(timeIntervalSinceNow: -86400), merchant: "Artisan Botany Supplies",
                        note: nil, categoryId: nil, receiptImagePath: nil,
                        isRecurring: false, recurrenceRule: nil, transferPairId: nil, isPending: false),
            "Lifestyle & Growth", "leaf", "#173124", "Chequing"
        ),
        (
            Transaction(id: UUID(), createdAt: .now, accountId: UUID(), amount: -2410.00,
                        date: Date(timeIntervalSinceNow: -172800), merchant: "Dividend Yield · Equity Fund",
                        note: nil, categoryId: nil, receiptImagePath: nil,
                        isRecurring: false, recurrenceRule: nil, transferPairId: nil, isPending: false),
            "Investment Income", "chart.line.uptrend.xyaxis", "#77574d", "Brokerage"
        ),
        (
            Transaction(id: UUID(), createdAt: .now, accountId: UUID(), amount: 3204.00,
                        date: Date(timeIntervalSinceNow: -86400), merchant: "Dividend Payment: CEDR",
                        note: nil, categoryId: nil, receiptImagePath: nil,
                        isRecurring: true, recurrenceRule: nil, transferPairId: nil, isPending: false),
            "Investment", "building.columns", "#1f3025", "Brokerage"
        ),
    ]

    VStack(spacing: 0) {
        ForEach(Array(mockTxns.enumerated()), id: \.offset) { _, item in
            let (txn, cat, icon, color, acc) = item
            TransactionRow(
                transaction: txn,
                categoryName: cat,
                categoryIcon: icon,
                categoryColor: color,
                accountName: acc
            )
            .padding(.horizontal, AppSpacing.xl)
        }
    }
    .background(Color.appSurfaceContainerLowest)
}

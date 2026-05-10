import SwiftUI

// MARK: - TransactionRow
// Displays a single transaction in list contexts (Dashboard, Transactions, Accounts screens).
// Layout: [icon badge] [description + meta] [date] [amount]
// Amount: primary color for income (+), onSurface for expenses.
// On hover (when onEdit/onDelete are wired), the date+amount slide left and
// edit/delete action icons fade in on the trailing edge.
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

    // Optional row actions. When either is non-nil, hover reveals icon controls
    // on the trailing edge.
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    @State private var isHovered = false

    private var hasActions: Bool { onEdit != nil || onDelete != nil }

    // Width reserved for the trailing actions cluster when revealed.
    private static let actionsRowWidth: CGFloat = 72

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
            iconBadge

            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.merchant)
                    .font(.appBody)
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

            Spacer(minLength: 0)

            Text(formattedDate)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)

            Text(formattedAmount)
                .font(.appBody)
                .foregroundStyle(isIncome ? Color.appPrimary : Color.appOnSurface)
                .frame(minWidth: 110, alignment: .trailing)
        }
        .padding(.vertical, AppSpacing.sm)
        // Reserve space on hover so date/amount slide left to make room.
        .padding(.trailing, hasActions && isHovered ? Self.actionsRowWidth : 0)
        .overlay(alignment: .trailing) {
            if hasActions {
                actionButtons
                    .opacity(isHovered ? 1 : 0)
                    .scaleEffect(isHovered ? 1 : 0.92, anchor: .trailing)
                    .offset(x: isHovered ? 0 : 6)
                    .allowsHitTesting(isHovered)
            }
        }
        .contentShape(Rectangle())
        .animation(.snappy(duration: 0.18, extraBounce: 0), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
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

    private var actionButtons: some View {
        HStack(spacing: AppSpacing.xs) {
            if let onEdit {
                actionButton(
                    systemImage: "pencil",
                    tint: Color.appOnSurfaceVariant,
                    accessibilityLabel: "Edit transaction",
                    action: onEdit
                )
            }
            if let onDelete {
                actionButton(
                    systemImage: "trash",
                    tint: Color.appError,
                    accessibilityLabel: "Delete transaction",
                    action: onDelete
                )
            }
        }
    }

    private func actionButton(
        systemImage: String,
        tint: Color,
        accessibilityLabel: String,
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
        .accessibilityLabel(accessibilityLabel)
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
                accountName: acc,
                onEdit: {},
                onDelete: {}
            )
            .padding(.horizontal, AppSpacing.xl)
        }
    }
    .background(Color.appSurfaceContainerLowest)
}

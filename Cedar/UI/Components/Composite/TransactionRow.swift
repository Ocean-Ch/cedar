import SwiftUI

// MARK: - TransactionRow
// Displays a single transaction in list contexts (Dashboard, Transactions, Accounts screens).
// Layout: [icon badge] [description + meta] [date] [amount]
// Amount: primary color for income (+), onSurface for expenses.
// When onEdit/onDelete are wired, hover reveals edit/delete icons on the trailing
// edge (see HoverRevealActions). No divider — rows are separated by
// AppSpacing.sm gap in the parent list.

/// The counter-leg(s) of a paired transfer, pre-resolved by the ViewModel (which
/// owns the account/currency lookups) for display in the transfer popover.
struct TransferLegDisplay: Identifiable {
    let id: UUID
    let merchant: String
    let accountName: String
    let dateText: String
    let amountText: String
    let isIncome: Bool
}

extension TransferLegDisplay {
    /// Builds the counter-leg rows for `source`'s transfer, drawn from any
    /// transaction set that contains the partner legs (`candidates`) and each
    /// formatted in its *own* account's currency. Shared by the Transactions and
    /// Accounts screens so the two popovers never format the same leg
    /// differently. Empty when `source` isn't a transfer or its partner is gone.
    static func legs(
        for source: Transaction,
        among candidates: [Transaction],
        accountMap: [UUID: Account]
    ) -> [TransferLegDisplay] {
        guard let pairId = source.transferPairId else { return [] }
        return candidates
            .filter { $0.transferPairId == pairId && $0.id != source.id }
            .sorted { $0.date < $1.date }
            .map { leg in
                let currency = accountMap[leg.accountId]?.currency ?? AppPreferences.displayCurrencyCode
                let magnitude = abs(NSDecimalNumber(decimal: leg.amount).doubleValue)
                    .formatted(.currency(code: currency))
                return TransferLegDisplay(
                    id: leg.id,
                    merchant: leg.merchant,
                    accountName: accountMap[leg.accountId]?.name ?? "—",
                    dateText: leg.date.formatted(.dateTime.month(.abbreviated).day()),
                    amountText: (leg.amount < 0 ? "−" : "+") + magnitude,
                    isIncome: leg.amount > 0
                )
            }
    }
}

struct TransactionRow: View {
    let transaction: Transaction

    /// The owning account's currency — `transaction.amount` is denominated in
    /// it, so formatting in anything else mislabels the figure (a CAD row is
    /// not "US$1,278"). Callers resolve it via their account map; the display
    /// currency is only a last-resort fallback for contexts with no account.
    var currencyCode: String? = nil

    // Optional display context — pass category/account names resolved by the ViewModel.
    var categoryName: String?
    var categoryIcon: String?
    var categoryColor: String?
    var accountName: String?

    // Optional: show relative timestamp instead of plain date (e.g. "Today, 10:42 AM")
    var relativeTimestamp: String? = nil

    // Optional row actions. When any is non-nil, hover reveals icon controls
    // on the trailing edge.
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    /// Clears the row's category (used by the category drill-in sheet, where
    /// edit/delete would be the wrong verbs — the row isn't being destroyed,
    /// just evicted from the category).
    var onRemoveCategory: (() -> Void)? = nil

    // Transfer inspection. When `onUnmarkTransfer` is provided, the Transfer
    // badge becomes a button that opens a popover showing the paired leg(s) and
    // an unmark action. `pairedLegs` is empty for an orphaned transfer.
    var pairedLegs: [TransferLegDisplay] = []
    var onUnmarkTransfer: (() -> Void)? = nil
    /// Off inside a `TransactionList`, whose day label already says it.
    var showsDate: Bool = true

    @State private var showingTransferPopover = false
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif

    private var isIncome: Bool {
        transaction.amount > 0
    }

    private var formattedAmount: String {
        // Through `MoneyFormat`, so a CAD row reads "CA$60.24" like its
        // account's balance does, not a bare "$" above a "US$" row.
        let formatted = MoneyFormat.single(
            abs(transaction.amount), currency: currencyCode ?? AppPreferences.displayCurrencyCode
        )
        return isIncome ? "+\(formatted)" : "-\(formatted)"
    }

    /// What the user actually entered when the row was denominated in a
    /// currency other than the account's — e.g. "US$993.18" under the
    /// converted CAD figure. Nil for same-currency rows.
    private var originalDenomination: String? {
        guard let originalAmount = transaction.originalAmount,
              let code = transaction.originalCurrency else { return nil }
        return MoneyFormat.single(abs(originalAmount), currency: code)
    }

    private var formattedDate: String {
        if let relative = relativeTimestamp { return relative }
        #if os(iOS)
        // This year goes without saying, and the width belongs to the merchant.
        if Calendar.current.isDate(transaction.date, equalTo: Date(), toGranularity: .year) {
            return transaction.date.formatted(.dateTime.month(.abbreviated).day())
        }
        #endif
        return transaction.date.formatted(date: .abbreviated, time: .omitted)
    }

    private var iconColor: Color {
        if let categoryColor { return Color.from(categoryColor: categoryColor) }
        return Color.appSurfaceContainerHigh
    }

    /// Frequency word ("Weekly", "Monthly", …) parsed from the stored rule, or
    /// just "Recurring" if the row is flagged but the rule didn't round-trip
    /// (defensive — shouldn't happen since the use cases require both).
    private var recurrenceLabel: String? {
        guard transaction.isRecurring else { return nil }
        if let rule = transaction.recurrenceRule,
           let parsed = RecurrenceRule.decode(rule) {
            return parsed.frequency.label
        }
        return "Recurring"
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
                    if let recurrence = recurrenceLabel {
                        if categoryName != nil || accountName != nil {
                            Text("·")
                                .font(.appBody)
                                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
                        }
                        recurrenceBadge(label: recurrence)
                    }
                    if transaction.transferPairId != nil {
                        if categoryName != nil || accountName != nil || recurrenceLabel != nil {
                            Text("·")
                                .font(.appBody)
                                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
                        }
                        transferBadgeElement
                    }
                    // On the phone the trailing column says "Pending" where
                    // the date goes; a third badge on the meta line would
                    // truncate the category and account it sits beside.
                    #if os(macOS)
                    if transaction.isPending {
                        if categoryName != nil || accountName != nil || recurrenceLabel != nil || transaction.transferPairId != nil {
                            Text("·")
                                .font(.appBody)
                                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
                        }
                        pendingBadge
                    }
                    #endif
                }

                #if os(iOS)
                if stacksAmount {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) { amountAndDate }
                        VStack(alignment: .leading, spacing: 2) { amountAndDate }
                    }
                    .lineLimit(1)
                }
                #endif
            }

            Spacer(minLength: 0)

            // Date + amount never compress or wrap — the merchant/meta column
            // truncates instead. On the narrow iPhone canvas they stack so the
            // row fits without squeezing either figure.
            #if os(iOS)
            if !stacksAmount {
                VStack(alignment: .trailing, spacing: 2) { amountAndDate }
                    .lineLimit(1)
                    .fixedSize()
            }
            #else
            if showsDate {
                Text(formattedDate)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            VStack(alignment: .trailing, spacing: 2) {
                Text(formattedAmount)
                    .font(.appBody)
                    .foregroundStyle(isIncome ? Color.appPrimary : Color.appOnSurface)
                if let original = originalDenomination {
                    Text(original)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                }
            }
            .frame(minWidth: 110, alignment: .trailing)
            #endif
        }
        .padding(.vertical, AppSpacing.sm)
        #if os(macOS)
        // Click anywhere on the row to open it — the hover pencil is a
        // shortcut, not the only way in (on iPhone a tap already opens it).
        // Buttons inside the row (transfer badge, hover actions) still win.
        .contentShape(Rectangle())
        .onTapGesture { onEdit?() }
        #endif
        .hoverActions(
            alignment: .trailing,
            actionsWidth: hoverItems.count > 1 ? 72 : 36,
            items: hoverItems
        )
        .hoverActionContext()
        .autoSummable(
            id: transaction.id,
            amount: transaction.amount,
            currency: currencyCode ?? AppPreferences.displayCurrencyCode,
            transferPair: transaction.transferPairId
        )
    }

    #if os(iOS)
    /// At accessibility text sizes the figure and the merchant can't share a
    /// line — the figure drops under it instead of pushing the row off-screen.
    private var stacksAmount: Bool { dynamicTypeSize.isAccessibilitySize }

    @ViewBuilder
    private var amountAndDate: some View {
        Text(formattedAmount)
            .font(.appBody)
            .foregroundStyle(isIncome ? Color.appPrimary : Color.appOnSurface)
        if let original = originalDenomination {
            Text(original)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
        }
        if transaction.isPending {
            Text("Pending")
                .appLabelStyle()
                .foregroundStyle(Color.appWarning)
        } else if showsDate {
            Text(formattedDate)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }
    #endif

    private var hoverItems: [HoverActionItem] {
        var items: [HoverActionItem] = []
        if let onEdit {
            items.append(HoverActionItem(
                systemImage: "pencil", label: "Edit transaction", action: onEdit
            ))
        }
        if let onRemoveCategory {
            items.append(HoverActionItem(
                systemImage: "tag.slash", label: "Remove from category", action: onRemoveCategory
            ))
        }
        if let onDelete {
            items.append(HoverActionItem(
                systemImage: "trash", tint: Color.appError, label: "Delete transaction", action: onDelete
            ))
        }
        return items
    }

    /// Inline glyph + label in the meta row. Capsule outline keeps it distinct
    /// from the surrounding category/account text without competing visually.
    private func recurrenceBadge(label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 9, weight: .regular))
            Text(label)
                .appLabelStyle()
        }
        .foregroundStyle(Color.appOnSurfaceVariant)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .overlay {
            Capsule()
                .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
        }
        // A capsule badge is all-or-nothing: refuse compression rather than
        // wrap its label letter-by-letter into a tall oval.
        .fixedSize()
    }

    /// The badge as it appears in the meta row. When `onUnmarkTransfer` is wired
    /// it becomes a button that opens the linked-transfer popover; otherwise it's
    /// a plain, static label (e.g. Dashboard/Accounts contexts).
    @ViewBuilder
    private var transferBadgeElement: some View {
        if onUnmarkTransfer != nil {
            Button { showingTransferPopover = true } label: { transferBadge }
                .buttonStyle(.plain)
                .help("Show linked transfer")
                .popover(isPresented: $showingTransferPopover, arrowEdge: .bottom) {
                    transferPopover
                }
        } else {
            transferBadge
        }
    }

    /// Marks a row whose money moves between the user's own accounts, so a
    /// paired transfer is visible at a glance (and clearly right-click-unmarkable).
    private var transferBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 9, weight: .regular))
            Text("Transfer")
                .appLabelStyle()
        }
        .foregroundStyle(Color.appOnSurfaceVariant)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .overlay {
            Capsule()
                .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
        }
        .fixedSize()
    }

    /// Popover contents: the paired counter-leg(s) plus an unmark action. Lets
    /// the user click into a transfer to see the other side (issue #12), and
    /// undo a mis-detected pairing in one place.
    private var transferPopover: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Linked transfer")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            if pairedLegs.isEmpty {
                Text("The paired transaction is no longer available. Unmark to count this as normal spending or income again.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(pairedLegs) { leg in
                        pairedLegRow(leg)
                    }
                }
            }

            Divider().overlay(Color.appOutlineVariant.opacity(0.2))

            AppButton(label: "Unmark transfer", variant: .secondary) {
                showingTransferPopover = false
                onUnmarkTransfer?()
            }
        }
        .padding(AppSpacing.lg)
        .frame(width: 300)
        .background(Color.appSurface)
    }

    private func pairedLegRow(_ leg: TransferLegDisplay) -> some View {
        HStack(spacing: AppSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(leg.merchant)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .lineLimit(1)
                Text("\(leg.accountName) · \(leg.dateText)")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            Spacer(minLength: AppSpacing.sm)
            Text(leg.amountText)
                .font(.appBody)
                .monospacedDigit()
                .foregroundStyle(leg.isIncome ? Color.appPrimary : Color.appOnSurface)
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    /// Flags a charge the bank hasn't posted yet. Pending rows stay visible in
    /// the list but don't count toward balances (see `Sequence.posted`), so the
    /// badge explains why a charge you can see isn't reflected in the balance.
    /// Tinted with the warning token to read as provisional, not neutral.
    private var pendingBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "clock")
                .font(.system(size: 9, weight: .regular))
            Text("Pending")
                .appLabelStyle()
        }
        .foregroundStyle(Color.appWarning)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .overlay {
            Capsule()
                .stroke(Color.appWarning.opacity(0.5), lineWidth: 1)
        }
        .fixedSize()
    }

    private var iconBadge: some View {
        // Uncategorized → neutral tag glyph in a muted surface circle.
        // Categorized → category icon in the category's own colour.
        let hasCategory = categoryIcon != nil
        let symbol = categoryIcon ?? "tag"
        let tint = hasCategory ? iconColor : Color.appOnSurfaceVariant
        let bg = hasCategory ? iconColor.opacity(0.15) : Color.appSurfaceContainerHigh

        return ZStack {
            Circle()
                .fill(bg)
                .frame(width: 36, height: 36)

            Image(systemName: symbol)
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(tint)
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
                        isRecurring: true, recurrenceRule: "FREQ=MONTHLY", transferPairId: nil, isPending: false),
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

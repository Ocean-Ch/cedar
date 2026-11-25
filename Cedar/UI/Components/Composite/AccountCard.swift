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

    /// Balance history for the selected period, oldest → newest. When non-nil
    /// and non-empty, renders a slim sparkline beneath the balance to give the
    /// card a sense of trajectory. The Accounts screen passes this; other
    /// surfaces leave it nil.
    var sparklinePoints: [Double]? = nil

    /// Period change as `(label, isPositive)` — e.g. `("+5.2%", true)`. When
    /// non-nil, renders a DeltaPill next to the balance.
    var periodChange: (label: String, isPositive: Bool)? = nil
    /// Short qualifier shown inside the DeltaPill, e.g. "1M" / "all-time".
    var periodContext: String? = nil
    /// Pre-formatted "money in" total for the selected period — sums of
    /// positive transactions. Nil hides the row.
    var inflowFormatted: String? = nil
    /// Pre-formatted "money out" total for the selected period — sums of
    /// absolute values of negative transactions. Nil hides the row.
    var outflowFormatted: String? = nil
    /// Pre-formatted gross internal-transfer totals for the period, one per
    /// direction, shown as ⇄ chips so IN/OUT stay "spending/income" while the
    /// balance still reconciles. Gross, never netted — a window holding both
    /// directions shows both chips. Nil (the default, and whenever a
    /// direction is zero) hides that chip.
    var transfersInFormatted: String? = nil
    var transfersOutFormatted: String? = nil

    // Optional row actions. When either is non-nil, hover reveals icon controls.
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    /// Tap handler for the dashed "+" variant when used as a grid placeholder.
    /// When non-nil, the empty card becomes a tappable button.
    var onAddTap: (() -> Void)? = nil

    /// When non-nil, renders a quiet "synced · {institution}" badge that opens
    /// a popover to unlink this account from its bank. Accounts screen only.
    var syncBadgeInstitution: String? = nil
    /// Invoked from the badge popover's Unlink action. Routes through the
    /// shared coordinator's confirmation alert.
    var onUnlinkSynced: (() -> Void)? = nil

    @State private var showSyncPopover = false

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

            // Balance — name above, currency value with the period DeltaPill
            // riding alongside it. The pill annotates *this* number, so they
            // share a baseline rather than the pill living in its own corner.
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(account.name)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)

                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                    MoneyAmountText(
                        parts: [MoneyFormat.singleParts(liveBalance ?? account.openingBalance, currency: account.currency)],
                        numeralFont: .appHeadlineSm,
                        prefixFont: .appLabel,
                        numeralColor: .appOnSurface,
                        prefixColor: .appOnSurfaceVariant
                    )
                    // A balance never wraps mid-number — shrink to fit narrow
                    // cards instead.
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    if let change = periodChange {
                        DeltaPill(
                            label: change.label,
                            context: periodContext,
                            isPositive: change.isPositive
                        )
                    }
                }
            }

            // Period balance sparkline — silhouette only, no axes.
            if let points = sparklinePoints, points.count >= 2 {
                AccountSparkline(points: points)
                    .frame(height: 36)
            }

            // Activity row — semantics depend on account type. Cash uses
            // IN/OUT (deposits vs withdrawals); credit uses PAID/CHARGED
            // (debt down vs up, with arrows inverted so the positive
            // direction always reads positive); investments hide the row
            // entirely because cash flow isn't the meaningful signal — that
            // story belongs to valuation change once we track it.
            if let flow = flowDisplay(for: account.type) {
                flowRow(flow)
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

            // Bank-sync footer — quiet chip; tap to manage this account's link.
            if let institution = syncBadgeInstitution {
                syncBadge(institution)
            }
        }
        .padding(AppSpacing.md)
        // Fill the grid cell rather than hugging the content. Cards in a row
        // carry different numbers of optional sections (sync badge, flow row,
        // budget bar), so hugging left short cards vertically centered in a
        // row sized by its tallest sibling — tags and balances no longer lined
        // up across the row. Filling top-aligned puts the slack at the bottom
        // of the card where it reads as breathing room. LazyVGrid proposes the
        // row height to each cell, so `.infinity` resolves to that, not to the
        // whole viewport.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .hoverActionContext()
    }

    // MARK: Bank-sync badge

    /// A muted "synced · {institution}" chip. Tapping opens a popover that
    /// explains the link and offers Unlink — the destructive confirm itself
    /// is the shared coordinator's alert, hosted by `.bankSyncFlow`.
    private func syncBadge(_ institution: String) -> some View {
        Button { showSyncPopover = true } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 9, weight: .semibold))
                Text("Synced · \(institution)")
                    .appLabelStyle()
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.8))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showSyncPopover, arrowEdge: .bottom) {
            syncPopover(institution)
        }
    }

    private func syncPopover(_ institution: String) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Synced with \(institution)")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Text("Cedar imports this account automatically. Unlink to keep its history but stop syncing.")
                    .appCaptionStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                PillButton(icon: nil, label: "Unlink", style: .destructive) {
                    showSyncPopover = false
                    onUnlinkSynced?()
                }
            }
        }
        .padding(AppSpacing.lg)
        .frame(width: 260)
    }

    // MARK: Activity flow row

    /// Per-type labeling for the period activity row. Returns nil to suppress
    /// the row entirely (investments). For cash and credit, the *amounts*
    /// remain the inflowFormatted / outflowFormatted strings passed in —
    /// labels and arrow semantics are what differ.
    private struct FlowDisplay {
        var positiveAmount: String?      // inflowFormatted
        var positiveLabel: String        // "in" / "paid"
        var positiveArrow: String        // SF Symbol name
        var negativeAmount: String?      // outflowFormatted
        var negativeLabel: String        // "out" / "charged"
        var negativeArrow: String        // SF Symbol name
    }

    private func flowDisplay(for type: AccountType) -> FlowDisplay? {
        switch type {
        case .chequing, .savings, .cash:
            // Money entering the account (positive amounts) is good →
            // up-and-out arrow, primary tint reads positive.
            return FlowDisplay(
                positiveAmount: inflowFormatted,
                positiveLabel: "in",
                positiveArrow: "arrow.up.right",
                negativeAmount: outflowFormatted,
                negativeLabel: "out",
                negativeArrow: "arrow.down.right"
            )
        case .credit:
            // Paying down debt (positive amounts on a credit account) is
            // the desirable direction — arrow points DOWN to mean "debt
            // decreasing" while keeping the primary tint as the "positive"
            // signal. Charges (negative amounts) increase debt → up arrow,
            // muted/warm tint.
            return FlowDisplay(
                positiveAmount: inflowFormatted,
                positiveLabel: "paid",
                positiveArrow: "arrow.down.right",
                negativeAmount: outflowFormatted,
                negativeLabel: "charged",
                negativeArrow: "arrow.up.right"
            )
        case .investment:
            // Cash flow isn't the meaningful signal for brokerage accounts —
            // valuation change is. Until that's tracked, the row is hidden
            // rather than rendering data that misleads.
            return nil
        }
    }

    /// Even with compact amounts, four chips can overflow a grid-width card.
    /// Degrade by dropping the transfer chips — the account detail header
    /// always shows all four — rather than truncating digits or wrapping to
    /// a second line, which would make card heights uneven across the grid.
    private func flowRow(_ flow: FlowDisplay) -> some View {
        ViewThatFits(in: .horizontal) {
            flowChips(flow, includeTransfers: true)
            flowChips(flow, includeTransfers: false)
        }
    }

    private func flowChips(_ flow: FlowDisplay, includeTransfers: Bool) -> some View {
        HStack(spacing: AppSpacing.sm) {
            if let amount = flow.positiveAmount {
                flowItem(
                    amount: amount,
                    label: flow.positiveLabel,
                    arrow: flow.positiveArrow,
                    arrowTint: Color.appPrimary.opacity(0.7)
                )
            }
            if flow.positiveAmount != nil && flow.negativeAmount != nil {
                Text("·")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.4))
            }
            if let amount = flow.negativeAmount {
                flowItem(
                    amount: amount,
                    label: flow.negativeLabel,
                    arrow: flow.negativeArrow,
                    arrowTint: Color.appOnSecondaryContainer.opacity(0.7)
                )
            }
            // Internal transfers as distinct, neutral chips — money moved
            // between the user's own accounts, kept out of IN/OUT but shown so
            // the balance change is explained. One chip per direction.
            if includeTransfers, let transfersIn = transfersInFormatted {
                if flow.positiveAmount != nil || flow.negativeAmount != nil {
                    Text("·")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.4))
                }
                flowItem(
                    amount: transfersIn,
                    label: "in",
                    arrow: "arrow.left.arrow.right",
                    arrowTint: Color.appOnSurfaceVariant.opacity(0.6)
                )
            }
            if includeTransfers, let transfersOut = transfersOutFormatted {
                if flow.positiveAmount != nil || flow.negativeAmount != nil || transfersInFormatted != nil {
                    Text("·")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.4))
                }
                flowItem(
                    amount: transfersOut,
                    label: "out",
                    arrow: "arrow.left.arrow.right",
                    arrowTint: Color.appOnSurfaceVariant.opacity(0.6)
                )
            }
        }
    }

    private func flowItem(amount: String, label: String, arrow: String, arrowTint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: arrow)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(arrowTint)
            Text(amount)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
                .lineLimit(1)
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.65))
        }
        // The chip reads as one unit ("↗ $14 in") — never letter-wrapped.
        .lineLimit(1)
        .fixedSize()
    }

    // MARK: Add-new card
    // When `onAddTap` is set the tile becomes a tappable affordance — used as
    // the trailing slot in the accounts grid so newcomers see a visual hook
    // alongside the header "+ Add Account" button.

    private var addNewCard: some View {
        Group {
            if let onAddTap {
                Button(action: onAddTap) {
                    addNewBody
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add Account")
            } else {
                addNewBody
            }
        }
    }

    private var addNewBody: some View {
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

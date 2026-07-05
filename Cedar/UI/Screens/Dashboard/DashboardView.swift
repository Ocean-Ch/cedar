import SwiftUI

// MARK: - DashboardView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. Aggregate value header (label + display balance + delta pill)
//   2. Two-column chart row: net-worth line card (~60%) | Budget Health card (~40%)
//   3. Top Categories card: vivid per-category tiles showing this month's leading spend
//   4. Recent Activity section: SectionHeader + TransactionRow list
//
// Typography: card titles use `appHeadlineSm` at Cormorant Regular weight.
// No `.fontWeight(.semibold)` overrides — see design-philosophy §3.

struct DashboardView: View {
    @State private var viewModel: DashboardViewModel
    @State private var selectedChartRange: ChartRange = .allTime
    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?
    @State private var hoveredNetWorthPoint: NetWorthDataPoint? = nil
    private let topCardHeight: CGFloat = 430
    var onNavigateToBudgets: (() -> Void)?
    var onNavigateToReview: (() -> Void)?

    init(
        viewModel: DashboardViewModel,
        onNavigateToBudgets: (() -> Void)? = nil,
        onNavigateToReview: (() -> Void)? = nil
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onNavigateToBudgets = onNavigateToBudgets
        self.onNavigateToReview = onNavigateToReview
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xxl) {
                headerSection
                if viewModel.unseenUncategorizedCount > 0 {
                    reviewNudgeCard
                }
                chartsRow
                topCategoriesSection
                recentActivitySection
            }
            .frame(maxWidth: 1240, alignment: .leading)
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.lg)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeEditViewModel(for: txn))
                // Desktop modal sizing only — on iPhone the sheet fills the screen.
                #if os(macOS)
                .frame(minWidth: 1040, idealWidth: 1120, minHeight: 720, idealHeight: 780)
                #endif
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
}

// MARK: - Header section

private extension DashboardView {
    var headerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Aggregate Value")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                MoneyAmountText(
                    parts: viewModel.netWorthParts,
                    numeralFont: .appDisplayXl,
                    prefixFont: .appHeadlineSm,
                    numeralColor: .appPrimary,
                    prefixColor: .appPrimary.opacity(0.55)
                )
                // A money figure must never wrap mid-number — on narrow
                // (iPhone) widths, shrink the hero to fit one line instead.
                .lineLimit(1)
                .minimumScaleFactor(0.5)

                if !viewModel.netWorthDelta.isEmpty {
                    DeltaPill(
                        label: viewModel.netWorthDelta,
                        context: "MTD",
                        isPositive: viewModel.isDeltaPositive
                    )
                }
            }
        }
    }
}

// MARK: - Review nudge card
// Slim banner between the hero and the chart row: how many *new*
// uncategorized transactions arrived, with a one-click jump to the
// Transactions screen's Uncategorized filter. This is what keeps the backlog
// from growing invisibly — it only renders while something new is waiting
// (marking rows as seen silences it without forcing a categorization).

private extension DashboardView {
    var reviewNudgeCard: some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "tray.full")
                .imageScale(.medium)
                .fontWeight(.thin)
                .foregroundStyle(Color.appPrimary)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(viewModel.unseenUncategorizedCount) new uncategorized transaction\(viewModel.unseenUncategorizedCount == 1 ? "" : "s")")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Text("Categorize them, or mark them as seen to keep them out of the way.")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            Spacer(minLength: AppSpacing.md)

            PillButton(icon: nil, label: "Review", style: .secondary) {
                onNavigateToReview?()
            }
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}

// MARK: - Charts row

private extension DashboardView {
    var chartsRow: some View {
        // Two columns on the wide desktop canvas; stacked full-width cards on
        // iPhone, where a fixed 400pt sibling would overflow the screen.
        #if os(macOS)
        HStack(alignment: .top, spacing: AppSpacing.md) {
            spendingTrajectoryCard
                .frame(maxWidth: .infinity)
                .layoutPriority(1)

            budgetHealthCard
                .frame(width: 400)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #else
        VStack(spacing: AppSpacing.md) {
            spendingTrajectoryCard
                .frame(maxWidth: .infinity)

            budgetHealthCard
                .frame(maxWidth: .infinity)
        }
        #endif
    }

    var spendingTrajectoryCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            HStack(alignment: .top) {
                cardHeader(title: "Net Worth")
                Spacer()
                trajectoryHoverReadout
            }

            NetWorthLineChart(
                dataPoints: displayNetWorthHistory,
                xDomain: displayRangeDomain,
                onHover: { hoveredNetWorthPoint = $0 }
            )
                .frame(height: 280)

            Spacer(minLength: AppSpacing.sm)
            dashboardQuickActionsBar
        }
        .frame(maxWidth: .infinity, minHeight: topCardHeight, maxHeight: topCardHeight, alignment: .top)
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .onChange(of: filteredNetWorthHistory.count) { _, _ in
            // Range switch resets the hover so a stale point can't linger.
            hoveredNetWorthPoint = nil
        }
    }

    /// Card-header readout shown on the right of the Net Worth title.
    /// • Hovering: amount in serif + date in label.
    /// • Idle: range-delta caption (% change across selected granularity) plus
    ///   a "Since …" line when the requested range exceeds available data.
    ///
    /// Both states live in a ZStack so the HStack reserves space for the
    /// taller (two-line hover) shape at all times — otherwise hovering would
    /// grow the header by a line and shove the chart down by ~16pt.
    var trajectoryHoverReadout: some View {
        let isHovering = hoveredNetWorthPoint != nil
        return ZStack(alignment: .topTrailing) {
            hoverReadoutContent
                .opacity(isHovering ? 1 : 0)
            idleReadoutContent
                .opacity(isHovering ? 0 : 1)
        }
    }

    /// Two-line layout: amount on top, date below. Rendered even when idle
    /// (with opacity 0) so the header reserves room for it.
    private var hoverReadoutContent: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(formattedAmount(hoveredNetWorthPoint?.amount ?? 0))
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)
                .monospacedDigit()
            Text((hoveredNetWorthPoint?.date ?? Date()).formatted(.dateTime.month(.abbreviated).day().year()))
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.9))
        }
    }

    @ViewBuilder
    private var idleReadoutContent: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let delta = rangeDelta {
                HStack(spacing: 4) {
                    Image(systemName: delta.isPositive ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text(delta.label)
                        .appLabelStyle()
                        .monospacedDigit()
                    Text("·")
                        .appLabelStyle()
                        .opacity(0.5)
                    Text(rangeContextLabel)
                        .appLabelStyle()
                }
                .foregroundStyle(Color.appOnSurfaceVariant)
            }
            if let caption = trackingSinceCaption {
                Text(caption)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))
            }
        }
    }

    private func formattedAmount(_ value: Double) -> String {
        value.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0)))
    }

    // ── Budget Health card ────────────────────────────────────────────────

    var budgetHealthCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            HStack(alignment: .top) {
                cardHeader(title: "Budget Health")
                Spacer()
                if viewModel.hasBudgets {
                    Text(viewModel.totalBudgetCaption)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .monospacedDigit()
                }
            }

            BudgetHealthRings(
                slices: viewModel.budgetUtilizationSlices,
                centerLabel: viewModel.hasBudgets ? viewModel.overallUtilizationFormatted : "0%",
                size: 230,
                mode: .utilization,
                centerSubLabel: viewModel.hasBudgets ? "USED" : nil
            )
            .frame(maxWidth: .infinity, alignment: .center)

            Spacer(minLength: AppSpacing.sm)

            if !viewModel.hasBudgets {
                budgetHealthEmptyState
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.topBudgetRows) { row in
                        budgetUtilizationRow(row)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: topCardHeight, maxHeight: topCardHeight, alignment: .top)
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    /// Shown when no budgets exist. A single outlined pill in the same
    /// vocabulary as the Budgets tab's empty state — replaces the older
    /// instructional copy ("Set monthly limits from the Budgets tab.")
    /// with a direct affordance that takes the user there.
    /// Centered horizontally so it sits on the same vertical axis as the
    /// rings above; left-aligned would orphan the CTA off the card's
    /// gravitational anchor.
    var budgetHealthEmptyState: some View {
        PillButton(
            icon: nil,
            label: "Set budget",
            style: .secondary
        ) {
            onNavigateToBudgets?()
        }
        .frame(maxWidth: .infinity)
    }

    func budgetUtilizationRow(_ row: BudgetUtilizationRow) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Circle()
                .fill(row.color)
                .frame(width: 8, height: 8)
            Text(row.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)
            Spacer(minLength: AppSpacing.xs)
            Text("\(row.spentFormatted) / \(row.budgetedFormatted)")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
            Text("\(row.utilizationPercent)%")
                .appLabelStyle()
                .foregroundStyle(row.isOverBudget ? Color.appError : Color.appOnSurfaceVariant)
                .monospacedDigit()
                .frame(minWidth: 36, alignment: .trailing)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    var dashboardQuickActionsBar: some View {
        SegmentedPillPicker(
            segments: ChartRange.allCases.map {
                .init(label: $0.label, value: $0)
            },
            selection: $selectedChartRange
        )
        .frame(maxWidth: .infinity, alignment: .center)
    }

    /// Endpoint-to-endpoint % change across the currently filtered window.
    /// Nil when there's nothing to compare against — single-point ranges or a
    /// zero baseline (avoids divide-by-zero, e.g., bankruptcy edge case).
    var rangeDelta: (label: String, isPositive: Bool)? {
        let pts = filteredNetWorthHistory.sorted { $0.date < $1.date }
        guard let first = pts.first, let last = pts.last, pts.count >= 2 else {
            return nil
        }
        guard abs(first.amount) > 0.005 else { return nil }
        let pct = (last.amount - first.amount) / abs(first.amount) * 100
        let sign = pct >= 0 ? "+" : ""
        return ("\(sign)\(String(format: "%.1f", pct))%", pct >= 0)
    }

    var rangeContextLabel: String { selectedChartRange.contextLabel }

    /// Daily snapshots clamped to the requested range. The lower bound is the
    /// later of (range floor, data start) — we never invent zero days before
    /// the ledger actually began.
    var filteredNetWorthHistory: [NetWorthDataPoint] {
        let domain = selectedRangeDomain
        return viewModel.netWorthHistory.filter { domain.contains($0.date) }
    }

    /// Domain for the chart's x-scale. Clamps the requested range to actual
    /// data — both ends.
    var selectedRangeDomain: ClosedRange<Date> {
        let now = Date()
        let sorted = viewModel.netWorthHistory.sorted { $0.date < $1.date }
        guard let dataStart = sorted.first?.date else {
            return now...now
        }
        let rangeFloor = selectedChartRange.lowerBoundDate(from: now) ?? dataStart
        let lower = max(rangeFloor, dataStart)
        let upper = max(sorted.last?.date ?? now, lower)
        // Guard against lower > upper if clock skew makes the math invalid.
        return lower <= upper ? lower...upper : upper...upper
    }

    /// Shown when the requested range would extend before the user's data —
    /// reassures them the timeline is honest, not broken.
    var trackingSinceCaption: String? {
        guard let dataStart = viewModel.dataStartDate else { return nil }
        let now = Date()
        let rangeFloor = selectedChartRange.lowerBoundDate(from: now)
        guard let rangeFloor, rangeFloor < dataStart else { return nil }
        return "Since \(dataStart.formatted(.dateTime.month(.abbreviated).day().year()))"
    }
}

private extension DashboardView {
    /// Chart is renderable as soon as we have at least two snapshots — one
    /// point would render as a dot, not a line, which reads as broken.
    var hasNetWorthData: Bool {
        filteredNetWorthHistory.count >= 2
    }

    /// Points fed to the chart. Falls back to a flat baseline at the current
    /// net worth across the display domain so a dashboard with a balance but
    /// no usable history (e.g., assets/liabilities with no transactions, or a
    /// brand-new account opened today) still reads as truthful instead of
    /// contradicting the hero with a $0 line.
    var displayNetWorthHistory: [NetWorthDataPoint] {
        if hasNetWorthData { return filteredNetWorthHistory }
        let domain = displayRangeDomain
        let amount = NSDecimalNumber(decimal: viewModel.netWorth).doubleValue
        return [
            NetWorthDataPoint(date: domain.lowerBound, amount: amount),
            NetWorthDataPoint(date: domain.upperBound, amount: amount),
        ]
    }

    /// X-domain for the chart. When data exists, defers to the clamped
    /// `selectedRangeDomain`; otherwise spans the selected range (or the last
    /// month for `.allTime`, which has no intrinsic anchor without data).
    var displayRangeDomain: ClosedRange<Date> {
        if hasNetWorthData { return selectedRangeDomain }
        let now = Date()
        let lower = selectedChartRange.lowerBoundDate(from: now)
            ?? Calendar.current.date(byAdding: .month, value: -1, to: now)
            ?? now
        return lower <= now ? lower...now : now...now
    }
}

// MARK: - Card headers
// Serif title used for dashboard cards & sections. The earlier eyebrow
// (uppercase Label) was dropped — categorical hints like "TRAJECTORY" /
// "THIS MONTH" added visual chrome without information the serif title
// didn't already convey.

private extension DashboardView {
    func cardHeader(title: String) -> some View {
        Text(title)
            .font(.appHeadlineSm)
            .foregroundStyle(Color.appPrimary)
    }
}

// MARK: - Top Categories section
// Full-width card under the chart row. Five vivid tiles surface the leading
// spend categories so the dashboard reads at a glance.

private extension DashboardView {
    var topCategoriesSection: some View {
        CategoryDistributionPanel(
            title: "Top Categories",
            items: viewModel.topCategories,
            totalLabel: "Tracked Total",
            totalFormatted: topCategoriesTotalFormatted,
            emptyMessage: "Categorize a few transactions to surface your leading spend.",
            legendColumns: topCategoriesLegendColumns
        )
    }

    /// Two legend columns fit the wide desktop card; iPhone gets one so each
    /// row keeps name + amount + share on a single line.
    var topCategoriesLegendColumns: Int {
        #if os(iOS)
        return 1
        #else
        return 2
        #endif
    }

    /// Sum of the currently-surfaced top categories. Labeled "Tracked Total" so
    /// it's not confused with the dashboard's headline net worth.
    var topCategoriesTotalFormatted: String {
        let total = viewModel.topCategories.reduce(0.0) { $0 + $1.amount }
        return total.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0)))
    }
}

// MARK: - Recent Activity section

private extension DashboardView {
    var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            cardHeader(title: "Recent Activity")

            if viewModel.recentTransactions.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("No recent transactions")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.75))
                }
                .padding(.vertical, AppSpacing.xs)
            } else {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.recentTransactions) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        TransactionRow(
                            transaction: txn,
                            currencyCode: viewModel.accountMap[txn.accountId]?.currency,
                            categoryName: category?.name,
                            categoryIcon: category?.icon,
                            categoryColor: category?.color,
                            onEdit: { editingTransaction = txn },
                            onDelete: { pendingDelete = txn }
                        )
                        .padding(.horizontal, AppSpacing.md)
                        .background(Color.appSurfaceContainerLowest)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
                    }
                }
            }
        }
    }
}

// MARK: - Preview

#Preview("DashboardView") {
    DashboardView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

#if os(iOS)
import SwiftUI

// MARK: - iPhoneDashboardView
// The phone's home screen. Same data as the macOS dashboard, re-ranked for a
// 400pt-wide glance:
//
//   1. Hero — net worth in the display serif with its month-to-date delta.
//      This *is* the page title; the navigation bar carries only the
//      Settings gear and the New Transaction "+".
//   2. Trajectory — the net-worth line, full width, no card, no card title
//      (the hero already named it). Range pills beneath; the range's own
//      delta sits above-right, mirroring the desktop card's idle readout.
//   3. Nudges — turning sync on (only while sync is off and there's
//      something worth a tap), then new uncategorized rows to review.
//   4. Budget Health — a compact rings + top-rows block that hands off to
//      the Budgets tab.
//   5. Top Categories — share bar + legend on the page surface.
//   6. Recent Activity — the last few rows, "See all" → Activity tab.
//
// Every section sits at the single page margin; sections separate by
// whitespace and tone, never by nesting a card inside the margin.

struct iPhoneDashboardView: View {
    var viewModel: DashboardViewModel
    var sync: CloudSyncCoordinator
    var onOpenSettings: () -> Void
    var onNewTransaction: () -> Void
    var onNavigateToBudgets: () -> Void
    var onNavigateToActivity: () -> Void
    var onNavigateToReview: () -> Void

    @State private var selectedChartRange: ChartRange = .allTime
    @State private var scrubbedPoint: NetWorthDataPoint?
    @State private var editingTransaction: Transaction?
    @State private var pendingDelete: Transaction?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: iPhoneLayout.sectionGap) {
                    hero
                    trajectory
                    if sync.offer != nil {
                        SyncOfferCard(sync: sync)
                    }
                    if viewModel.unseenUncategorizedCount > 0 {
                        reviewNudge
                    }
                    budgetHealth
                        .id("budgetHealth")
                    topCategories
                    recentActivity
                }
                .padding(.horizontal, iPhoneLayout.margin)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.xl)
            }
            #if DEBUG
            .onAppear {
                if iPhoneDebugRoute.route == "scrolled" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        proxy.scrollTo("budgetHealth", anchor: .top)
                    }
                }
            }
            #endif
        }
        .background(Color.appSurface)
        .iPhoneSoftEdge()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape", action: onOpenSettings)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("New Transaction", systemImage: "plus", action: onNewTransaction)
            }
        }
        .onAppear { viewModel.load() }
        .refreshable { viewModel.load() }
        .sheet(item: $editingTransaction, onDismiss: { viewModel.load() }) { txn in
            NewTransactionView(viewModel: viewModel.makeEditViewModel(for: txn))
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
            Text(DeleteTransactionMessage.text(for: txn))
        }
    }
}

// MARK: - Hero

private extension iPhoneDashboardView {
    var hero: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Net Worth")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            MoneyAmountText(
                parts: viewModel.netWorthParts,
                numeralFont: .appDisplayXl,
                prefixFont: .appHeadlineSm,
                numeralColor: .appPrimary,
                prefixColor: .appPrimary.opacity(0.55)
            )
            // A money figure never wraps mid-number — shrink to fit one line.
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Trajectory

private extension iPhoneDashboardView {
    var chartWindow: NetWorthChartWindow {
        viewModel.chartWindow(for: selectedChartRange)
    }

    var trajectory: some View {
        let window = chartWindow
        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            // Trailing readout, as on the desktop card: the range delta when
            // idle, the scrubbed day's amount + date while a finger drags the
            // chart. Both stay laid out so the taller one reserves the height
            // and scrubbing never nudges the chart down.
            HStack {
                Spacer()
                ZStack(alignment: .topTrailing) {
                    scrubReadout
                        .opacity(scrubbedPoint == nil ? 0 : 1)
                    rangeReadout(window)
                        .opacity(scrubbedPoint == nil ? 1 : 0)
                }
            }
            .frame(minHeight: 14)

            NetWorthLineChart(
                dataPoints: window.points,
                xDomain: window.domain,
                onHover: { scrubbedPoint = $0 }
            )
                .frame(height: 190)

            SegmentedPillPicker(
                segments: ChartRange.allCases.map { .init(label: $0.label, value: $0) },
                selection: $selectedChartRange
            )
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onChange(of: selectedChartRange) { _, _ in
            // A range switch redraws the line; a stale point can't linger.
            scrubbedPoint = nil
        }
    }

    var scrubReadout: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text((scrubbedPoint?.amount ?? 0).formatted(
                .currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0))
            ))
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)
                .monospacedDigit()
            Text((scrubbedPoint?.date ?? Date()).formatted(.dateTime.month(.abbreviated).day().year()))
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.9))
        }
    }

    func rangeReadout(_ window: NetWorthChartWindow) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let delta = window.delta {
                HStack(spacing: 4) {
                    Image(systemName: delta.isPositive ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text(delta.label)
                        .appLabelStyle()
                        .monospacedDigit()
                    Text("·")
                        .appLabelStyle()
                        .opacity(0.5)
                    Text(selectedChartRange.contextLabel)
                        .appLabelStyle()
                }
                .foregroundStyle(Color.appOnSurfaceVariant)
            }
            if let caption = window.trackingSinceCaption {
                Text(caption)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))
            }
        }
    }
}

// MARK: - Review nudge

private extension iPhoneDashboardView {
    var reviewNudge: some View {
        let count = viewModel.unseenUncategorizedCount
        return Button(action: onNavigateToReview) {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: "tray.full")
                    .imageScale(.medium)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appPrimary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(count) new uncategorized transaction\(count == 1 ? "" : "s")")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                    Text("Review them, or mark them as seen.")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
                Spacer(minLength: AppSpacing.sm)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
            }
            .padding(AppSpacing.md)
            .background(Color.appSurfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Budget Health

private extension iPhoneDashboardView {
    var budgetHealth: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            iPhoneSectionTitle("Budget Health") {
                if viewModel.hasBudgets {
                    iPhoneSectionLink(label: "Budgets", action: onNavigateToBudgets)
                }
            }

            if viewModel.hasBudgets {
                Button(action: onNavigateToBudgets) {
                    HStack(alignment: .center, spacing: AppSpacing.lg) {
                        BudgetHealthRings(
                            slices: viewModel.budgetUtilizationSlices,
                            centerLabel: viewModel.overallUtilizationFormatted,
                            size: 156,
                            mode: .utilization,
                            centerSubLabel: "USED"
                        )
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            Text(viewModel.totalBudgetCaption)
                                .appLabelStyle()
                                .foregroundStyle(Color.appOnSurfaceVariant)
                                .monospacedDigit()
                            ForEach(viewModel.topBudgetRows.prefix(3)) { row in
                                budgetRow(row)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                PillButton(icon: nil, label: "Set budget", style: .secondary, action: onNavigateToBudgets)
            }
        }
    }

    func budgetRow(_ row: BudgetUtilizationRow) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Circle()
                .fill(row.color)
                .frame(width: 8, height: 8)
            Text(row.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)
            Spacer(minLength: AppSpacing.xs)
            Text("\(row.utilizationPercent)%")
                .appLabelStyle()
                .foregroundStyle(row.isOverBudget ? Color.appError : Color.appOnSurfaceVariant)
                .monospacedDigit()
                .fixedSize()
        }
    }
}

// MARK: - Top Categories

private extension iPhoneDashboardView {
    var topCategories: some View {
        CategoryShareSection(
            title: "Top Categories",
            items: viewModel.topCategories,
            totalLabel: "Tracked",
            totalFormatted: topCategoriesTotalFormatted,
            emptyMessage: "Categorize a few transactions to surface your leading spend."
        )
    }

    var topCategoriesTotalFormatted: String {
        let total = viewModel.topCategories.reduce(0.0) { $0 + $1.amount }
        return total.formatted(.currency(code: AppPreferences.displayCurrencyCode).precision(.fractionLength(0)))
    }
}

// MARK: - Recent Activity

private extension iPhoneDashboardView {
    var recentActivity: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            iPhoneSectionTitle("Recent Activity") {
                if !viewModel.recentTransactions.isEmpty {
                    iPhoneSectionLink(label: "See all", action: onNavigateToActivity)
                }
            }

            if viewModel.recentTransactions.isEmpty {
                Text("No recent transactions")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.75))
            } else {
                iPhoneRowGroup {
                    ForEach(viewModel.recentTransactions.prefix(5)) { txn in
                        let category = txn.categoryId.flatMap { viewModel.categoryMap[$0] }
                        Button {
                            editingTransaction = txn
                        } label: {
                            TransactionRow(
                                transaction: txn,
                                currencyCode: viewModel.accountMap[txn.accountId]?.currency,
                                categoryName: category?.name,
                                categoryIcon: category?.icon,
                                categoryColor: category?.color
                            )
                            .padding(.horizontal, AppSpacing.md)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { editingTransaction = txn } label: { Label("Edit", systemImage: "pencil") }
                            Button(role: .destructive) { pendingDelete = txn } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                }
            }
        }
    }
}
#endif

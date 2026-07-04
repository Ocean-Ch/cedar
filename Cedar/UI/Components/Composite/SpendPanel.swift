import SwiftUI

// MARK: - SpendPanel
// Full-width dashboard panel that gives "how much you spent" the same
// first-class treatment Net Worth gets: an eyebrow label → big figure → inline
// delta pill (the Aggregate Value header's structure), a month-over-month trend
// chart, and the category breakdown as supporting detail beneath.
//
// It replaces the old "Top Categories" card, absorbing that legend as its detail
// section. There is deliberately no second "Tracked Total" readout — the headline
// is the panel's one total, so the number can never drift from the breakdown.
//
// Period is always the current calendar month, month-to-date (matching Budget
// Health's cadence); there's no range picker here by design.

struct SpendPanel: View {
    /// Headline figure as MoneyParts — one element in Convert mode, one per
    /// currency in Per-currency mode (rendered inline with explicit prefixes,
    /// exactly like the Net Worth hero).
    let totalParts: [MoneyFormat.MoneyParts]
    /// Whether any spend was tracked this month. Drives the zero-activity read.
    let hasActivity: Bool
    /// Period-over-period delta, or nil to suppress the pill (no activity / no
    /// prior baseline). Always computed in converted terms — never per currency.
    let delta: SpendComparison.Delta?
    /// One point per month for the trend chart (6-month lookback), converted.
    let monthlySeries: [MonthlySpendPoint]
    /// Leading categories for the breakdown, shares taken against the headline
    /// total so a row's percent reads as "share of what you spent."
    let categoryItems: [TopCategorySpend]
    /// Share (0…1) of spend beyond the listed leaders — a muted bar tail so the
    /// bar represents the full headline total while the legend stays top-N.
    var remainderShare: Double? = nil

    private var hasSpendHistory: Bool { monthlySeries.contains { $0.amount > 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            headline
            if hasSpendHistory {
                SpendBarChart(points: monthlySeries)
                    .frame(height: 120)
            }
            breakdown
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    // MARK: Headline

    private var headline: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Spend · This Month")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                // Even at zero, `totalParts` renders a plain "$0" figure (never
                // blank) under the eyebrow — reading as "$0 spent this month."
                MoneyAmountText(
                    parts: totalParts,
                    numeralFont: .appDisplayLg,
                    prefixFont: .appHeadlineSm,
                    numeralColor: hasActivity ? .appPrimary : .appPrimary.opacity(0.55),
                    prefixColor: .appPrimary.opacity(0.55)
                )

                if let delta {
                    DeltaPill(
                        label: delta.label,
                        context: "vs last month",
                        isPositive: !delta.increased,
                        arrowUp: delta.increased
                    )
                }
            }
        }
    }

    // MARK: Breakdown

    @ViewBuilder
    private var breakdown: some View {
        if categoryItems.isEmpty {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: "tag")
                    .imageScale(.medium)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
                Text("Categorize a few transactions to surface your leading spend.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))
                Spacer()
            }
            .padding(.vertical, AppSpacing.sm)
        } else {
            CategoryShareStrip(
                items: categoryItems,
                remainderShare: remainderShare,
                legendColumns: 2
            )
        }
    }
}

// MARK: - Preview

#Preview("SpendPanel") {
    SpendPanel(
        totalParts: [MoneyFormat.singleParts(3_240, currency: "USD", fractionDigits: 0)],
        hasActivity: true,
        delta: SpendComparison.Delta(label: "+12%", increased: true),
        monthlySeries: MonthlySpendPoint.previewSeries([2_980, 3_420, 2_610, 3_910, 3_180, 3_240]),
        categoryItems: [
            TopCategorySpend(id: UUID(), name: "Housing",   icon: "house",      color: .indigo, amount: 1_850, share: 0.57),
            TopCategorySpend(id: UUID(), name: "Groceries", icon: "cart",       color: .green,  amount: 640,   share: 0.20),
            TopCategorySpend(id: UUID(), name: "Dining",    icon: "fork.knife", color: .orange, amount: 410,   share: 0.13),
        ],
        remainderShare: 0.10
    )
    .frame(width: 760)
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

import SwiftUI

// MARK: - CategoryShareStrip
// The stacked share bar + legend grid shared by `CategoryDistributionPanel`
// (Dashboard "Top Categories", Categories "Top Expenses/Income") and the
// dashboard Spend panel. Extracted so every surface renders category
// composition in one visual language — the single source of truth
// `CategoryDistributionPanel` used to own inline. Chrome-free: the caller owns
// the surrounding card.

struct CategoryShareStrip: View {
    let items: [TopCategorySpend]
    /// Optional muted trailing bar segment for "everything beyond the listed
    /// leaders," sized as a share (0…1) of the same total the items' shares are
    /// taken against. Bar-only — it never gets a legend row. Lets the bar
    /// represent the full total (reading as 100%) while the legend stays a
    /// compact top-N. Nil for callers that already list every slice.
    var remainderShare: Double? = nil
    /// Legend column count — Dashboard uses 2 (wide card); Categories panels in
    /// a side-by-side layout pass 1 to keep rows readable.
    var legendColumns: Int = 2

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            stackedShareBar
            legendGrid
        }
    }

    private var stackedShareBar: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(items) { item in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(item.color)
                        .frame(width: max(6, geo.size.width * item.share))
                }
                if let remainderShare, remainderShare > 0.001 {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.appOutlineVariant)
                        .frame(width: max(6, geo.size.width * remainderShare))
                }
            }
        }
        .frame(height: 12)
    }

    private var legendGrid: some View {
        let columns = Array(repeating: GridItem(.flexible()), count: max(1, legendColumns))
        return LazyVGrid(columns: columns, alignment: .leading, spacing: AppSpacing.sm) {
            ForEach(items) { item in
                legendRow(item)
            }
        }
    }

    private func legendRow(_ item: TopCategorySpend) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Circle()
                .fill(item.color)
                .frame(width: 8, height: 8)
            Text(item.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)
            Spacer(minLength: AppSpacing.sm)
            Text(item.amountFormatted)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .monospacedDigit()
            Text("\(item.sharePercent)%")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
                .frame(minWidth: 32, alignment: .trailing)
        }
    }
}

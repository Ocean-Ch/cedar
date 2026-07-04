import SwiftUI

// MARK: - CategoryDistributionPanel
// Synthesized "where money flows" visual used on both Dashboard ("Top
// Categories") and Categories ("Top Expenses" / "Top Income"): a titled card
// wrapping a `CategoryShareStrip` (stacked bar + legend). The strip is the
// shared source of truth so this card, the Categories panels, and the Spend
// panel all speak the same visual language.

struct CategoryDistributionPanel: View {
    /// Optional uppercase label above the serif title. Dashboard omits it;
    /// the Categories screen still uses it to differentiate "Top Expenses"
    /// vs "Top Income" panels that sit side by side.
    var eyebrow: String? = nil
    let title: String
    let items: [TopCategorySpend]
    /// Optional right-aligned readout in the header, e.g. "Tracked Total".
    var totalLabel: String? = nil
    var totalFormatted: String? = nil
    /// Copy shown when `items` is empty.
    var emptyMessage: String = "No data yet."
    /// Legend column count — Dashboard uses 2 (wide card), Categories panels
    /// in a side-by-side layout default to 1 to keep rows readable.
    var legendColumns: Int = 2

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            header
            if items.isEmpty {
                emptyState
            } else {
                CategoryShareStrip(items: items, legendColumns: legendColumns)
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                if let eyebrow {
                    Text(eyebrow)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
                Text(title)
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimary)
            }
            Spacer()
            if !items.isEmpty, let label = totalLabel, let value = totalFormatted {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(label)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                    Text(value)
                        .font(.appHeadlineSm)
                        .foregroundStyle(Color.appPrimary)
                        .monospacedDigit()
                }
            }
        }
    }

    private var emptyState: some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "tag")
                .imageScale(.medium)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
            Text(emptyMessage)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))
            Spacer()
        }
        .padding(.vertical, AppSpacing.sm)
    }
}

import SwiftUI

// MARK: - CategoryDistributionPanel
// Synthesized "where money flows" visual used on both Dashboard ("Top
// Categories") and Categories ("Top Expenses" / "Top Income"). One horizontal
// stacked bar (segment widths = share) above a legend grid. Single source of
// truth so both screens speak the same visual language.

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
    /// When set, each legend row opens that category (its transactions for
    /// the period shown). Without it the rows are plain read-outs.
    var onSelect: ((TopCategorySpend) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            header
            if items.isEmpty {
                emptyState
            } else {
                stackedShareBar
                legendGrid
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

    private var stackedShareBar: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(items) { item in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(item.color)
                        .frame(width: max(6, geo.size.width * item.share))
                }
            }
        }
        .frame(height: 12)
    }

    private var legendGrid: some View {
        let columns = Array(repeating: GridItem(.flexible()), count: max(1, legendColumns))
        return LazyVGrid(columns: columns, alignment: .leading, spacing: AppSpacing.sm) {
            ForEach(items) { item in
                if let onSelect {
                    Button { onSelect(item) } label: {
                        legendRow(item)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Show \(item.name) transactions")
                } else {
                    legendRow(item)
                }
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
            // Money never wraps mid-number — the category name truncates first.
            Text(item.amountFormatted)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
            Text("\(item.sharePercent)%")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
                .frame(minWidth: 32, alignment: .trailing)
                .fixedSize()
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

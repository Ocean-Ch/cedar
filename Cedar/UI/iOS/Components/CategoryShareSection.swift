#if os(iOS)
import SwiftUI

// MARK: - CategoryShareSection
// The phone's rendering of the desktop `CategoryDistributionPanel`: title and
// total on one line, the stacked share bar, then one legend row per category.
// No card — the section sits directly on the page surface at the page
// margin so the bar and the legend get the full width. A card here would
// inset the content twice (page margin + card padding) and that double
// inset is exactly what made the July prototype feel crammed.

struct CategoryShareSection: View {
    let title: String
    let items: [TopCategorySpend]
    var totalLabel: String? = nil
    var totalFormatted: String? = nil
    var emptyMessage: String = "No data yet."
    /// Optional trailing accessory on the title row when there is no total
    /// (a link, a segmented toggle).
    var trailing: AnyView? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            header
            if items.isEmpty {
                emptyState
            } else {
                shareBar
                legend
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)
            Spacer(minLength: AppSpacing.md)
            if !items.isEmpty, let label = totalLabel, let value = totalFormatted {
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                    Text(label)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                    Text(value)
                        .font(.appHeadlineSm)
                        .foregroundStyle(Color.appPrimary)
                        .monospacedDigit()
                }
            } else if let trailing {
                trailing
            }
        }
    }

    private var shareBar: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(items) { item in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(item.color)
                        .frame(width: max(6, geo.size.width * item.share))
                }
            }
        }
        .frame(height: 10)
    }

    private var legend: some View {
        VStack(spacing: AppSpacing.sm + 2) {
            ForEach(items) { item in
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
                        .lineLimit(1)
                        .fixedSize()
                    Text("\(item.sharePercent)%")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .monospacedDigit()
                        .frame(minWidth: 36, alignment: .trailing)
                        .fixedSize()
                }
            }
        }
    }

    private var emptyState: some View {
        Text(emptyMessage)
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))
            .padding(.vertical, AppSpacing.xs)
    }
}
#endif

#if os(iOS)
import SwiftUI

// MARK: - SpendingRow
// One category on the Spending tab. With a budget the row leads with what's
// left and shows the meter; without, it's the amount and how that compares
// with last month. Same badge, same margins, so the two sections scan as
// one list.

struct SpendingRow: View {
    let category: Category
    var metric: CategorySpendMetric? = nil
    var entry: BudgetOverview.Entry? = nil

    private var tint: Color { Color.from(categoryColor: category.color) }

    var body: some View {
        HStack(alignment: entry == nil ? .center : .top, spacing: AppSpacing.md) {
            badge
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        name
                        Spacer(minLength: AppSpacing.sm)
                        figure
                    }
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        name
                        figure
                    }
                }
                if let entry {
                    BudgetMeter(pace: entry.pace)
                        .padding(.vertical, AppSpacing.xs)
                    caption(detail(entry))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm + AppSpacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var badge: some View {
        RoundedRectangle(cornerRadius: AppRadius.lg)
            .fill(tint.opacity(0.15))
            .frame(width: 36, height: 36)
            .overlay {
                Image(systemName: category.icon)
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(tint)
                    // Decorative, in a fixed badge: it must not outgrow it.
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .accessibilityHidden(true)
    }

    private var name: some View {
        Text(category.name)
            .font(.appBody)
            .foregroundStyle(Color.appOnSurface)
            .lineLimit(1)
    }

    @ViewBuilder
    private var figure: some View {
        if let entry {
            Text(entry.pace.headline)
                .font(.appBody)
                .foregroundStyle(entry.pace.state.textTint)
                .monospacedDigit()
                .lineLimit(1)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                if let metric, metric.changeFormatted != "—" {
                    caption(metric.changeFormatted)
                }
                Text(metric.map(\.amountFormatted) ?? "—")
                    .font(.appBody)
                    .foregroundStyle(metric == nil ? Color.appOnSurfaceVariant : Color.appOnSurface)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.appCaption)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .monospacedDigit()
    }

    /// "US$249 of US$300", plus the window when it isn't the month, and the
    /// warning in words: amber alone is a shade away from the normal bar.
    private func detail(_ entry: BudgetOverview.Entry) -> String {
        var text = entry.pace.spentOfLimit
        switch entry.budget.period {
        case .monthly: break
        case .weekly:  text += " this week"
        case .custom:
            if let end = entry.budget.endDate {
                text += " until \(end.formatted(.dateTime.month(.abbreviated).day()))"
            }
        }
        return entry.pace.state == .near ? text + " · nearly spent" : text
    }
}
#endif

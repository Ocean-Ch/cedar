#if os(iOS)
import SwiftUI

// MARK: - BudgetTile
// Half-width budget tile for the phone's two-column allocation grid — the
// desktop `BudgetCard` reduced to what a glance needs: which category, how
// much of the budget is gone, and how much is left. The full spent-of-budget
// figures live one tap away in the editor.

struct BudgetTile: View {
    let category: Category
    let summary: CategorySpendSummary

    private var tint: Color { Color.from(categoryColor: category.color) }
    private var currency: String { AppPreferences.displayCurrencyCode }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(alignment: .top) {
                ZStack {
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .fill(tint.opacity(0.15))
                        .frame(width: 30, height: 30)
                    Image(systemName: category.icon)
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(tint)
                }
                Spacer(minLength: AppSpacing.xs)
                Text("\(Int((summary.utilization * 100).rounded()))%")
                    .appLabelStyle()
                    .foregroundStyle(summary.isOverspent ? Color.appSecondary : Color.appOnSurfaceVariant)
                    .monospacedDigit()
            }

            Text(category.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)

            // Money never wraps mid-number — shrink to fit the half width.
            Text(summary.spent.formatted(.currency(code: currency).precision(.fractionLength(0))))
                .font(.appHeadlineSm)
                .foregroundStyle(summary.isOverspent ? Color.appSecondary : Color.appOnSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            BudgetProgressBar(spent: summary.spent, total: summary.budgeted)

            Text(footer)
                .appLabelStyle()
                .foregroundStyle(summary.isOverspent ? Color.appSecondary : Color.appOnSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .contentShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    private var footer: String {
        let remaining = abs(summary.remaining).formatted(.currency(code: currency).precision(.fractionLength(0)))
        return summary.isOverspent ? "\(remaining) over" : "\(remaining) left of \(summary.budgeted.formatted(.currency(code: currency).precision(.fractionLength(0))))"
    }
}
#endif

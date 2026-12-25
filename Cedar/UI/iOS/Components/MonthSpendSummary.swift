#if os(iOS)
import SwiftUI

// MARK: - MonthSpendSummary
// A month's money in one glance: the total, one bar, one sentence. The
// Dashboard's "This Month" block and the head of the Spending tab are the
// same component, so the two can't tell different stories.
//
// With budgets the bar is their meter (what's used, where today is) and the
// sentence is what's left. Without, it's the share bar: which categories the
// total is made of, in the colours of the rows beneath.

struct MonthSpendSummary: View {
    let label: String
    let parts: [MoneyFormat.MoneyParts]
    var overview: BudgetOverview = .empty
    var shares: [TopCategorySpend] = []
    var categoryName: (UUID) -> String? = { _ in nil }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(label)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                MoneyAmountText(
                    parts: parts.isEmpty ? [zero] : parts,
                    numeralFont: .appDisplayLg,
                    prefixFont: .appHeadlineSm,
                    numeralColor: .appOnSurface,
                    prefixColor: .appOnSurfaceVariant
                )
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }

            if let total = overview.total {
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    BudgetMeter(pace: total, height: 10, labelsTick: true)
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        budgetLine(total)
                        overLine
                    }
                }
            } else {
                if !shares.isEmpty {
                    ShareBar(segments: shares.map { .init(id: $0.id, color: $0.categoryColor, share: $0.share) })
                }
                overLine
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var zero: MoneyFormat.MoneyParts {
        MoneyFormat.singleParts(0, currency: AppPreferences.displayCurrencyCode, fractionDigits: 0)
    }

    private func budgetLine(_ total: BudgetPace) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                headline(total)
                Spacer(minLength: AppSpacing.md)
                daysLeft(total)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                headline(total)
                daysLeft(total)
            }
        }
    }

    /// "US$360 left of US$1,510 budgeted" / "US$50 over the US$1,510
    /// budgeted". Names the whole the bar stands for: it is only the budgeted
    /// part of the total printed above it.
    private func headline(_ total: BudgetPace) -> some View {
        let joiner = total.daysLeft > 0 && total.state != .over ? "of" : "the"
        let scope = overview.totalCoversAll ? "budgeted" : "in monthly budgets"
        return Text("\(total.headline) \(joiner) \(BudgetPace.money(total.limit)) \(scope)")
            .font(.appBody)
            .foregroundStyle(total.state == .over ? Color.appError : Color.appOnSurface)
            .monospacedDigit()
    }

    @ViewBuilder
    private func daysLeft(_ total: BudgetPace) -> some View {
        if let days = total.daysLeftLabel {
            Text(days)
                .font(.appCaption)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
        }
    }

    /// The overspent ones by name: a healthy total can hide them.
    @ViewBuilder
    private var overLine: some View {
        let names = overview.over.compactMap { categoryName($0.budget.categoryId) }
        if !names.isEmpty {
            Text(names.count <= 3
                 ? "Over budget: \(names.formatted(.list(type: .and)))"
                 : "\(names.count) categories over budget")
                .font(.appCaption)
                .foregroundStyle(Color.appError)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif

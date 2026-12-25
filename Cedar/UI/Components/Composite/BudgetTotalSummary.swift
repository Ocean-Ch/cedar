import SwiftUI

// MARK: - BudgetTotalSummary
// The monthly budgets as one: what's left, one bar, and which budgets are
// over. Heads the Mac's Budgets screen and the Dashboard's Budget Health
// card. The overspent names stay in a quiet tone behind a red dot, because a
// healthy total can hide them but the bars below already say how much.

struct BudgetTotalSummary: View {
    enum Size { case page, card }

    let overview: BudgetOverview
    let size: Size
    let categoryName: (UUID) -> String?

    var body: some View {
        if let total = overview.total {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        headline(total)
                        Spacer(minLength: AppSpacing.md)
                        window(total)
                    }
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        headline(total)
                        window(total)
                    }
                }
                BudgetMeter(pace: total, height: 10, labelsTick: true)
                overspent
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    /// "US$360 left of US$1,510" / "US$50 over the US$1,510 limit"
    private func headline(_ total: BudgetPace) -> some View {
        let isOver = total.state == .over
        let figure = Text(BudgetPace.money(abs(total.remaining)))
            .font(size == .page ? .appDisplayLg : .appHeadline)
            .foregroundStyle(Color.appOnSurface)
        let limit = BudgetPace.money(total.limit)
        let rest = Text(isOver ? " over the \(limit) limit" : " left of \(limit)")
            .font(.appHeadlineSm)
            .foregroundStyle(Color.appOnSurfaceVariant)
        return Text("\(figure)\(rest)")
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    /// Says so when a weekly or custom budget was left out of the total.
    @ViewBuilder
    private func window(_ total: BudgetPace) -> some View {
        let parts = [overview.totalCoversAll ? nil : "Monthly budgets", total.daysLeftLabel].compactMap { $0 }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.appCaption)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
                .fixedSize()
        }
    }

    @ViewBuilder
    private var overspent: some View {
        let names = overview.over.compactMap { categoryName($0.budget.categoryId) }
        let count = "\(names.count) over budget"
        if names.count > 3 {
            dotted(count)
        } else if !names.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AppSpacing.md) {
                    ForEach(Array(names.enumerated()), id: \.offset) { dotted($0.element) }
                }
                .accessibilityElement()
                .accessibilityLabel("Over budget: \(names.formatted(.list(type: .and)))")
                dotted(count)
            }
        }
    }

    private func dotted(_ text: String) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Circle()
                .fill(Color.appError)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.appCaption)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

// MARK: - Preview

#Preview("BudgetTotalSummary") {
    let viewModel = BudgetsViewModel.preview
    VStack(spacing: AppSpacing.xxl) {
        BudgetTotalSummary(overview: viewModel.overview, size: .page) { _ in "Food & Dining" }
        BudgetTotalSummary(overview: viewModel.overview, size: .card) { _ in "Food & Dining" }
            .frame(width: 352)
    }
    .padding(AppSpacing.xl)
    .frame(width: 800)
    .background(Color.appSurface)
}

import SwiftUI

// MARK: - CategorySpendSummary
// Value struct passed by ViewModel — decouples BudgetCard from any budget
// query logic. Stays named for the category whose spend it describes; the
// rendering surface (BudgetCard) is what cares about budgeted-vs-spent.

struct CategorySpendSummary {
    let spent: Double
    let budgeted: Double
    /// The budget's own "nearly spent" point, 0…1.
    var nearAt: Double = 0.8

    var remaining: Double { budgeted - spent }
    var utilization: Double { budgeted > 0 ? spent / budgeted : 0 }
    var isOverspent: Bool { spent > budgeted }
}

// MARK: - BudgetCard
// Renders a single budgeted category on the Budgets tab Allocation Ledger:
// category icon, name, spent / budgeted totals, a BudgetProgressBar, and a
// "X% utilized / $Y left" footer. Overspent variant shows OVERSPENT badge.
// When onEdit / onDelete are wired, hover reveals action icons in the
// top-right; any existing top-right content (e.g. OVERSPENT badge) nudges
// left to make room. See HoverRevealActions.

struct BudgetCard: View {
    let category: Category
    let summary: CategorySpendSummary

    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var editLabel: String = "Edit budget"
    var deleteLabel: String = "Delete budget"

    /// Rounded, not truncated; a real but tiny spend reads "<1%", never "0%".
    private var utilizationLabel: String {
        let percent = Int((summary.utilization * 100).rounded())
        if summary.spent > 0, percent == 0 { return "<1% utilized" }
        return "\(percent)% utilized"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(alignment: .top) {
                ZStack {
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .fill(Color.from(categoryColor: category.color).opacity(0.15))
                        .frame(width: 32, height: 32)
                    Image(systemName: category.icon)
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.from(categoryColor: category.color))
                }

                Spacer()

                if summary.isOverspent {
                    Text("OVERSPENT")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSecondaryContainer)
                        .padding(.horizontal, AppSpacing.xs + 2)
                        .padding(.vertical, 2)
                        .background(Color.appSecondaryContainer)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.default))
                }
            }
            .hoverActions(
                alignment: .topTrailing,
                onEdit: onEdit,
                onDelete: onDelete,
                editLabel: editLabel,
                deleteLabel: deleteLabel
            )

            Text(category.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)

            HStack(alignment: .firstTextBaseline) {
                // Money never wraps mid-number: the spent figure scales down
                // and the cap label holds its shape on narrow cards.
                Text(summary.spent.formatted(.currency(code: AppPreferences.displayCurrencyCode)))
                    .font(.appHeadlineSm)
                    .foregroundStyle(summary.isOverspent ? Color.appSecondary : Color.appOnSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text("of \(summary.budgeted.formatted(.currency(code: AppPreferences.displayCurrencyCode)))")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .lineLimit(1)
                    .fixedSize()
            }

            BudgetProgressBar(spent: summary.spent, total: summary.budgeted, nearAt: summary.nearAt)

            HStack {
                Text(utilizationLabel)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .lineLimit(1)
                    .fixedSize()

                Spacer()

                if summary.isOverspent {
                    Text("\(abs(summary.remaining).formatted(.currency(code: AppPreferences.displayCurrencyCode))) over")
                        .appLabelStyle()
                        .foregroundStyle(Color.appSecondary)
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    Text("\(summary.remaining.formatted(.currency(code: AppPreferences.displayCurrencyCode))) left")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .padding(AppSpacing.md)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .hoverActionContext()
    }
}

// MARK: - Preview

#Preview("BudgetCard") {
    let cats: [(Category, CategorySpendSummary)] = [
        (
            Category(id: UUID(), createdAt: .now, name: "Housing & Utilities",
                     color: "#173124", icon: "house", parentCategoryId: nil, isSystem: false, kind: .expense),
            CategorySpendSummary(spent: 1200, budgeted: 1500)
        ),
        (
            Category(id: UUID(), createdAt: .now, name: "Food & Dining",
                     color: "#77574d", icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense),
            CategorySpendSummary(spent: 930, budgeted: 800)
        ),
        (
            Category(id: UUID(), createdAt: .now, name: "Wellness & Care",
                     color: "#1f3025", icon: "heart", parentCategoryId: nil, isSystem: false, kind: .expense),
            CategorySpendSummary(spent: 310, budgeted: 400)
        ),
    ]

    ScrollView {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                  spacing: AppSpacing.md) {
            ForEach(Array(cats.enumerated()), id: \.offset) { _, pair in
                BudgetCard(category: pair.0, summary: pair.1, onEdit: {}, onDelete: {})
            }
        }
        .padding(AppSpacing.xl)
    }
    .frame(width: 720)
    .background(Color.appSurface)
}

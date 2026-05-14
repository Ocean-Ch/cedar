import SwiftUI

// MARK: - CategorySpendSummary
// Value struct passed by ViewModel — decouples CategoryCard from any budget query logic.

struct CategorySpendSummary {
    let spent: Double
    let budgeted: Double

    var remaining: Double { budgeted - spent }
    var utilization: Double { budgeted > 0 ? spent / budgeted : 0 }
    var isOverspent: Bool { spent > budgeted }
}

// MARK: - CategoryCard
// Shows category icon, name, budget amount, spent amount, a BudgetProgressBar,
// and a "X% utilized / $Y left" footer. Overspent variant shows OVERSPENT badge.
// When onEdit/onDelete are wired, hover reveals action icons in the top-right;
// any existing top-right content (e.g. OVERSPENT badge) nudges left to make
// room. See HoverRevealActions.
// Last-in-grid add-new variant: dashed border, centered +.

struct CategoryCard: View {
    let category: Category
    let summary: CategorySpendSummary

    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            // Header row: icon + overspent badge — badge slides left on hover; actions overlay trailing.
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
                editLabel: "Edit category",
                deleteLabel: "Delete category"
            )

            // Category name
            Text(category.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)

            // Budget amounts
            HStack(alignment: .firstTextBaseline) {
                Text(summary.spent.formatted(.currency(code: "USD")))
                    .font(.appHeadlineSm)
                    .foregroundStyle(summary.isOverspent ? Color.appSecondary : Color.appOnSurface)

                Text("of \(summary.budgeted.formatted(.currency(code: "USD")))")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            BudgetProgressBar(spent: summary.spent, total: summary.budgeted)

            // Footer: utilization % + remaining
            HStack {
                Text("\(Int(summary.utilization * 100))% utilized")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)

                Spacer()

                if summary.isOverspent {
                    Text("\(abs(summary.remaining).formatted(.currency(code: "USD"))) over")
                        .appLabelStyle()
                        .foregroundStyle(Color.appSecondary)
                } else {
                    Text("\(summary.remaining.formatted(.currency(code: "USD"))) left")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
        }
        .padding(AppSpacing.md)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .hoverActionContext()
    }
}

// MARK: - CategoryTaxonomyCard
// Compact identity-only card used on the Categories tab. Shows icon, name,
// month-to-date spend, and a same-period MoM trend. Edit/delete reveal on
// hover; system categories suppress edit (their identity is fixed) but can
// still be deleted — a small lock glyph signals the locked identity.

struct CategoryTaxonomyCard: View {
    let category: Category
    var spendMetric: CategorySpendMetric? = nil

    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(alignment: .top) {
                ZStack {
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .fill(Color.from(categoryColor: category.color).opacity(0.15))
                        .frame(width: 36, height: 36)
                    Image(systemName: category.icon)
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.from(categoryColor: category.color))
                }
                Spacer()
                kindBadge
            }
            .hoverActions(
                alignment: .topTrailing,
                onEdit: onEdit,
                onDelete: onDelete,
                editLabel: "Edit category",
                deleteLabel: "Delete category"
            )

            HStack(spacing: AppSpacing.xs) {
                Text(category.name)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .lineLimit(1)
                if category.isSystem {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .regular))
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.45))
                        .help("System category — identity is locked.")
                }
            }

            spendFooter
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .hoverActionContext()
    }

    @ViewBuilder
    private var spendFooter: some View {
        let metric = spendMetric
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
            Text(metric?.amountFormatted ?? "—")
                .font(.appHeadlineSm)
                .foregroundStyle(
                    (metric?.currentAmount ?? 0) > 0
                        ? Color.appOnSurface
                        : Color.appOnSurfaceVariant.opacity(0.6)
                )
            Spacer(minLength: AppSpacing.xs)
            if let metric, metric.currentAmount > 0 || metric.previousAmount > 0 {
                Text(metric.changeFormatted)
                    .appLabelStyle()
                    .foregroundStyle(trendColor(for: metric))
            }
        }
    }

    /// Increases are coloured with the warm secondary tone for expenses
    /// (more spent is "bad") and the primary tone for income (more earned is
    /// "good"). Decreases swap. New/flat reads as a neutral variant.
    private func trendColor(for metric: CategorySpendMetric) -> Color {
        let isIncome = category.kind == .income
        guard metric.percentChange != nil else {
            // "New" — treat as a positive signal for income, neutral for expense.
            return isIncome ? Color.appPrimary : Color.appOnSurfaceVariant
        }
        if metric.isIncrease {
            return isIncome ? Color.appPrimary : Color.appSecondary
        } else {
            return isIncome ? Color.appSecondary : Color.appPrimary
        }
    }

    private var kindBadge: some View {
        let isIncome = category.kind == .income
        return Text(isIncome ? "INCOME" : "EXPENSE")
            .appLabelStyle()
            .foregroundStyle(isIncome ? Color.appPrimary : Color.appOnSurfaceVariant)
            .padding(.horizontal, AppSpacing.xs + 2)
            .padding(.vertical, 2)
            .overlay {
                Capsule()
                    .stroke(
                        isIncome
                            ? Color.appPrimary.opacity(0.45)
                            : Color.appOutlineVariant.opacity(0.7),
                        lineWidth: 1
                    )
            }
    }
}

// MARK: - Add-new Category Card

struct AddCategoryCard: View {
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: AppRadius.xl)
                    .stroke(
                        Color.appOutlineVariant.opacity(0.3),
                        style: StrokeStyle(lineWidth: 1, dash: [6, 4])
                    )

                VStack(spacing: AppSpacing.sm) {
                    Image(systemName: "plus")
                        .imageScale(.large)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
                    Text("Add New Category")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
                        .multilineTextAlignment(.center)
                }
            }
            .frame(minHeight: 160)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Preview

#Preview("CategoryCard") {
    let cats: [(Category, CategorySpendSummary)] = [
        (
            Category(id: UUID(), createdAt: .now, name: "Housing & Utilities",
                     color: "#173124", icon: "house", parentCategoryId: nil, isSystem: false, kind: .expense),
            CategorySpendSummary(spent: 1200, budgeted: 1500)
        ),
        (
            Category(id: UUID(), createdAt: .now, name: "Food & Dining",
                     color: "#77574d", icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense),
            CategorySpendSummary(spent: 930, budgeted: 800)   // overspent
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
                CategoryCard(category: pair.0, summary: pair.1, onEdit: {}, onDelete: {})
            }
            AddCategoryCard(action: {})
        }
        .padding(AppSpacing.xl)
    }
    .frame(width: 720)
    .background(Color.appSurface)
}

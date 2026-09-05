import SwiftUI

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
    /// The EXPENSE / INCOME capsule. The iPhone grid hides it — there the
    /// kind toggle above the grid already names what every card is.
    var showsKindBadge: Bool = true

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
                if showsKindBadge {
                    kindBadge
                }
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
            // Money never wraps mid-number — scale down on narrow cards.
            Text(metric?.amountFormatted ?? "—")
                .font(.appHeadlineSm)
                .foregroundStyle(
                    (metric?.currentAmount ?? 0) > 0
                        ? Color.appOnSurface
                        : Color.appOnSurfaceVariant.opacity(0.6)
                )
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: AppSpacing.xs)
            if let metric, metric.currentAmount > 0 || metric.previousAmount > 0 {
                Text(metric.changeFormatted)
                    .appLabelStyle()
                    .foregroundStyle(trendColor(for: metric))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    /// Increases are coloured with the warm secondary tone for expenses
    /// (more spent is "bad") and the primary tone for income (more earned is
    /// "good"). Decreases swap. New/flat reads as a neutral variant.
    private func trendColor(for metric: CategorySpendMetric) -> Color {
        let isIncome = category.kind == .income
        guard metric.percentChange != nil else {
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

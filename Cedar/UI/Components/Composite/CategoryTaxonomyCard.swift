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

    /// Amount and its change side by side when the card is wide enough;
    /// otherwise the change drops under the amount. The figure always reads
    /// whole — it must never give way to its own label.
    @ViewBuilder
    private var spendFooter: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                amountText
                Spacer(minLength: AppSpacing.xs)
                changeText
            }
            VStack(alignment: .leading, spacing: 2) {
                amountText
                changeText
            }
        }
    }

    private var amountText: some View {
        Text(spendMetric?.amountFormatted ?? "—")
            .font(.appHeadlineSm)
            .foregroundStyle(
                (spendMetric?.currentAmount ?? 0) > 0
                    ? Color.appOnSurface
                    : Color.appOnSurfaceVariant.opacity(0.6)
            )
            .lineLimit(1)
            .fixedSize()
    }

    @ViewBuilder
    private var changeText: some View {
        if let metric = spendMetric, metric.currentAmount > 0 || metric.previousAmount > 0 {
            Text(metric.changeFormatted)
                .appLabelStyle()
                .foregroundStyle(trendColor(for: metric))
                .lineLimit(1)
                .fixedSize()
        }
    }

    /// Increases are coloured with the warm secondary tone for expenses
    /// (more spent is "bad") and the primary tone for income (more earned is
    /// "good"). Decreases swap. New/flat reads as a neutral variant.
    private func trendColor(for metric: CategorySpendMetric) -> Color {
        let isIncome = category.kind == .income
        guard let change = metric.percentChange else {
            return isIncome ? Color.appPrimary : Color.appOnSurfaceVariant
        }
        if Int((change * 100).rounded()) == 0 { return Color.appOnSurfaceVariant }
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

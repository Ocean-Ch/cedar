import SwiftUI

// MARK: - BudgetCard
// One budget on the Budgets screen: the category, what's left or over, its
// bar, and the figures behind it. When onEdit / onDelete are wired, hover
// reveals action icons in the top-right. See HoverRevealActions.

struct BudgetCard: View {
    let category: Category
    let entry: BudgetOverview.Entry

    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var editLabel: String = "Edit budget"
    var deleteLabel: String = "Delete budget"

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack {
                badge
                Spacer()
            }
            .hoverActions(
                alignment: .topTrailing,
                onEdit: onEdit,
                onDelete: onDelete,
                editLabel: editLabel,
                deleteLabel: deleteLabel
            )

            // Money never wraps or truncates; a long name gives way.
            HStack(alignment: .firstTextBaseline) {
                Text(category.name)
                    .foregroundStyle(Color.appOnSurface)
                    .lineLimit(1)
                Spacer(minLength: AppSpacing.sm)
                Text(entry.pace.headline)
                    .foregroundStyle(entry.pace.state.textTint)
                    .monospacedDigit()
                    .fixedSize()
            }
            .font(.appBody)

            BudgetMeter(pace: entry.pace)
                .padding(.vertical, AppSpacing.xs)

            Text(entry.detail)
                .font(.appCaption)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(AppSpacing.md)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .hoverActionContext()
    }

    private var badge: some View {
        RoundedRectangle(cornerRadius: AppRadius.lg)
            .fill(Color.from(categoryColor: category.color).opacity(0.15))
            .frame(width: 32, height: 32)
            .overlay {
                Image(systemName: category.icon)
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.from(categoryColor: category.color))
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Preview

#Preview("BudgetCard") {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: AppSpacing.md)], spacing: AppSpacing.md) {
        ForEach(BudgetsViewModel.preview.categoryRows) { row in
            BudgetCard(category: row.category, entry: row.entry, onEdit: {}, onDelete: {})
        }
    }
    .padding(AppSpacing.xl)
    .frame(width: 720)
    .background(Color.appSurface)
}

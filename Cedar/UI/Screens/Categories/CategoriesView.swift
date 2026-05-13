import SwiftUI

// MARK: - CategoriesView
// Pure taxonomy surface — manage the *set* of categories (identity, kind,
// color, icon). Budget allocations live on the Budgets tab.
// Layout (top to bottom):
//   1. "Categories" header + Expense/Income filter pill + Restore Defaults
//   2. Grid of CategoryTaxonomyCard + AddCategoryCard

struct CategoriesView: View {
    @State private var viewModel: CategoriesViewModel
    @State private var editingCategory: Category?
    @State private var pendingDelete: Category?
    var onAddCategory: (() -> Void)?

    init(viewModel: CategoriesViewModel, onAddCategory: (() -> Void)? = nil) {
        _viewModel = State(initialValue: viewModel)
        self.onAddCategory = onAddCategory
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                headerSection
                distributionSection
                gridSection
            }
            .padding(AppSpacing.xl)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
        .sheet(item: $editingCategory, onDismiss: { viewModel.load() }) { category in
            NewCategoryView(viewModel: viewModel.makeEditViewModel(for: category))
        }
        .alert(
            "Delete this category?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { category in
            Button("Delete", role: .destructive) {
                viewModel.deleteCategory(category.id)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { category in
            Text("\(category.name) will be permanently removed. Transactions in this category will become uncategorized.")
        }
    }
}

// MARK: - Header

private extension CategoriesView {
    var headerSection: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Categories")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appOnSurface)
                Text("Taxonomy for the transactions ledger.")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            Spacer()
            kindFilterPills
            if viewModel.missingSystemCount > 0 {
                Button {
                    viewModel.restoreDefaults()
                } label: {
                    HStack(spacing: AppSpacing.xs) {
                        Image(systemName: "arrow.counterclockwise")
                            .imageScale(.small)
                            .fontWeight(.regular)
                        Text("Restore Defaults")
                    }
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                }
                .buttonStyle(.plain)
                .help("Re-add the \(viewModel.missingSystemCount) built-in \(viewModel.missingSystemCount == 1 ? "category" : "categories") you've removed.")
            }
        }
    }

    /// Three-segment capsule: All / Expense / Income. Sets `viewModel.kindFilter`.
    var kindFilterPills: some View {
        HStack(spacing: 0) {
            kindPill(label: "All", value: nil)
            kindPill(label: "Expense", value: .expense)
            kindPill(label: "Income", value: .income)
        }
        .padding(3)
        .background(Color.appSurfaceContainerLow)
        .clipShape(Capsule())
    }

    func kindPill(label: String, value: CategoryKind?) -> some View {
        let isSelected = viewModel.kindFilter == value
        return Button {
            viewModel.kindFilter = value
        } label: {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(isSelected ? Color.appOnPrimary : Color.appOnSurfaceVariant)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.xs + 1)
                .background(Capsule().fill(isSelected ? Color.appPrimary : Color.clear))
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
    }
}

// MARK: - Distribution panels

private extension CategoriesView {
    /// Two side-by-side panels — expense distribution on the left, income on
    /// the right. Same visual language as the dashboard's "Top Categories"
    /// panel, narrower legend (one column) to fit the split layout.
    var distributionSection: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            CategoryDistributionPanel(
                eyebrow: "Where Money Goes",
                title: "Top Expenses",
                items: viewModel.topExpenseDistribution,
                totalLabel: "This Month",
                totalFormatted: viewModel.expenseTotalFormatted,
                emptyMessage: "Tag a few expenses to surface where it goes.",
                legendColumns: 1
            )
            CategoryDistributionPanel(
                eyebrow: "Where Money Comes From",
                title: "Top Income",
                items: viewModel.topIncomeDistribution,
                totalLabel: "This Month",
                totalFormatted: viewModel.incomeTotalFormatted,
                emptyMessage: "Tag a few inflows to surface income sources.",
                legendColumns: 1
            )
        }
    }
}

// MARK: - Grid

private extension CategoriesView {
    var gridSection: some View {
        let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: columns, spacing: AppSpacing.md) {
            ForEach(viewModel.filteredCategories) { category in
                CategoryTaxonomyCard(
                    category: category,
                    onEdit: category.isSystem ? nil : { editingCategory = category },
                    onDelete: { pendingDelete = category }
                )
            }
            AddCategoryCard(action: { onAddCategory?() })
        }
    }
}

// MARK: - Preview

#Preview("CategoriesView") {
    CategoriesView(viewModel: .preview)
        .frame(width: 900, height: 600)
}

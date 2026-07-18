import SwiftUI

// MARK: - CategoriesView
// Pure taxonomy surface — manage the *set* of categories (identity, kind,
// color, icon). Budget allocations live on the Budgets tab.
// Layout (top to bottom):
//   1. "Categories" header + Restore Defaults
//   2. Top Expenses / Top Income distribution panels
//   3. Controls row: kind filter (left) + sort menu (right)
//   4. Grid of CategoryTaxonomyCard + AddCategoryCard
// Tapping a card opens CategoryTransactionsView — the category's transactions.

struct CategoriesView: View {
    @State private var viewModel: CategoriesViewModel
    @State private var editingCategory: Category?
    @State private var viewingCategory: Category?
    @State private var pendingDelete: Category?
    @State private var showRules = false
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
                gridControlsSection
                gridSection
            }
            .padding(AppSpacing.xl)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
        .sheet(item: $editingCategory, onDismiss: { viewModel.load() }) { category in
            NewCategoryView(viewModel: viewModel.makeEditViewModel(for: category))
        }
        .sheet(item: $viewingCategory, onDismiss: { viewModel.load() }) { category in
            CategoryTransactionsView(viewModel: viewModel.makeCategoryTransactionsViewModel(for: category))
        }
        .sheet(isPresented: $showRules, onDismiss: { viewModel.load() }) {
            RulesView(viewModel: viewModel.makeRulesViewModel())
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
        HStack(alignment: .bottom, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Categories")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appOnSurface)
                Text("Taxonomy for the transactions ledger.")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            Spacer()
            MonthNavigator(
                monthLabel: viewModel.monthLabel,
                options: viewModel.availableMonths,
                canGoPrevious: viewModel.canGoPrevious,
                canGoNext: viewModel.canGoNext,
                onPrevious: { viewModel.goPreviousMonth() },
                onNext: { viewModel.goNextMonth() },
                onSelect: { viewModel.selectMonth($0) }
            )
            Button {
                showRules = true
            } label: {
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: "arrow.triangle.branch")
                        .imageScale(.small)
                        .fontWeight(.regular)
                    Text("Rules")
                }
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            }
            .buttonStyle(.plain)
            .help("Auto-categorization rules — run on every new transaction.")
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
        SegmentedPillPicker<CategoryKind?>(
            segments: [
                .init(label: "All",     value: nil),
                .init(label: "Expense", value: .expense),
                .init(label: "Income",  value: .income),
            ],
            selection: $viewModel.kindFilter
        )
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
                title: "Top Expenses",
                items: viewModel.topExpenseDistribution,
                totalLabel: viewModel.periodTotalLabel,
                totalFormatted: viewModel.expenseTotalFormatted,
                emptyMessage: "Tag a few expenses to surface where it goes.",
                legendColumns: 1
            )
            CategoryDistributionPanel(
                title: "Top Income",
                items: viewModel.topIncomeDistribution,
                totalLabel: viewModel.periodTotalLabel,
                totalFormatted: viewModel.incomeTotalFormatted,
                emptyMessage: "Tag a few inflows to surface income sources.",
                legendColumns: 1
            )
        }
    }
}

// MARK: - Controls row

private extension CategoriesView {
    /// Filter pills sit directly above the grid (the surface they actually
    /// affect); a sort menu mirrors them on the right. Same capsule vocabulary
    /// as the header pill so the controls feel of a piece with the rest of
    /// the surface.
    var gridControlsSection: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            kindFilterPills
            PillButton(label: "Add Category", style: .secondary) {
                onAddCategory?()
            }
            Spacer()
            sortMenu
        }
    }

    var sortMenu: some View {
        Menu {
            ForEach(CategorySortOption.allCases) { option in
                Button {
                    viewModel.sortOption = option
                } label: {
                    if viewModel.sortOption == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "arrow.up.arrow.down")
                    .imageScale(.small)
                    .fontWeight(.regular)
                Text(viewModel.sortOption.label)
                    .font(.appBody)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.thin)
            }
            .foregroundStyle(Color.appOnSurfaceVariant)
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs + 1)
            .background(
                Capsule().fill(Color.appSurfaceContainerLow)
            )
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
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
                    spendMetric: viewModel.categorySpend[category.id],
                    onEdit: category.isSystem ? nil : { editingCategory = category },
                    onDelete: { pendingDelete = category }
                )
                // Whole-card tap drills into the category's transactions. The
                // hover edit/delete buttons sit above this gesture, so they
                // still win when clicked directly.
                .contentShape(RoundedRectangle(cornerRadius: AppRadius.xl))
                .onTapGesture { viewingCategory = category }
            }
        }
    }
}

// MARK: - Preview

#Preview("CategoriesView") {
    CategoriesView(viewModel: .preview)
        .frame(width: 900, height: 600)
}

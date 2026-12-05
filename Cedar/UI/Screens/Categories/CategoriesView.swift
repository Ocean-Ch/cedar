import SwiftUI

// MARK: - CategoriesView
// Pure taxonomy surface — manage the *set* of categories (identity, kind,
// color, icon) and the flat tag vocabulary. Budget allocations live on the
// Budgets tab.
// Layout (top to bottom):
//   1. "Categories" header + month navigator
//   2. Top Expenses / Top Income distribution panels
//   3. Controls row: kind filter, Add Category, Rules, Restore Defaults
//      (left) + sort menu (right)
//   4. Grid of CategoryTaxonomyCard
//   5. Tags section — chips with rename/delete, plus a New Tag affordance
// Tapping a card opens CategoryTransactionsView — the category's transactions.

struct CategoriesView: View {
    @State private var viewModel: CategoriesViewModel
    @State private var editingCategory: Category?
    @State private var viewingCategory: Category?
    @State private var pendingDelete: Category?
    @State private var showRules = false
    @State private var showNewTagAlert = false
    @State private var newTagName = ""
    @State private var renamingTag: Tag?
    @State private var renameTagName = ""
    @State private var pendingTagDelete: Tag?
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
                tagsSection
            }
            .frame(maxWidth: AppSpacing.pageMaxWidth, alignment: .leading)
            .padding(AppSpacing.xl)
            // Fill the scroll view, so it — and its scrollbar — span the
            // window; the capped column above sits centered inside.
            .frame(maxWidth: .infinity)
        }
        .autoSumViewport()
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
        .alert("New Tag", isPresented: $showNewTagAlert) {
            TextField("Name", text: $newTagName)
            Button("Create") {
                viewModel.createTag(name: newTagName)
                newTagName = ""
            }
            Button("Cancel", role: .cancel) { newTagName = "" }
        }
        .alert(
            "Rename Tag",
            isPresented: Binding(
                get: { renamingTag != nil },
                set: { if !$0 { renamingTag = nil } }
            )
        ) {
            TextField("Name", text: $renameTagName)
            Button("Rename") {
                if let tag = renamingTag {
                    viewModel.renameTag(tag.id, to: renameTagName)
                }
                renamingTag = nil
            }
            Button("Cancel", role: .cancel) { renamingTag = nil }
        }
        .alert(
            "Delete this tag?",
            isPresented: Binding(
                get: { pendingTagDelete != nil },
                set: { if !$0 { pendingTagDelete = nil } }
            ),
            presenting: pendingTagDelete
        ) { tag in
            Button("Delete", role: .destructive) {
                viewModel.deleteTag(tag.id)
                pendingTagDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingTagDelete = nil }
        } message: { tag in
            Text("\(tag.name) will be removed from every transaction that carries it.")
        }
    }
}

// MARK: - Header

private extension CategoriesView {
    var headerSection: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            Text("Categories")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)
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
            expensePanel
            incomePanel
        }
    }

    var expensePanel: some View {
        CategoryDistributionPanel(
            title: "Top Expenses",
            items: viewModel.topExpenseDistribution,
            totalLabel: viewModel.periodTotalLabel,
            totalFormatted: viewModel.expenseTotalFormatted,
            emptyMessage: "Tag a few expenses to surface where it goes.",
            legendColumns: 1,
            onSelect: { openCategory(id: $0.id) }
        )
    }

    var incomePanel: some View {
        CategoryDistributionPanel(
            title: "Top Income",
            items: viewModel.topIncomeDistribution,
            totalLabel: viewModel.periodTotalLabel,
            totalFormatted: viewModel.incomeTotalFormatted,
            emptyMessage: "Tag a few inflows to surface income sources.",
            legendColumns: 1,
            onSelect: { openCategory(id: $0.id) }
        )
    }

    /// A panel row opens the same drill-in as the category's card.
    func openCategory(id: UUID) {
        viewingCategory = viewModel.categories.first { $0.id == id }
    }
}

// MARK: - Controls row

private extension CategoriesView {
    /// Filter pills sit directly above the grid (the surface they actually
    /// affect); a sort menu mirrors them on the right. Same capsule vocabulary
    /// as the header pill so the controls feel of a piece with the rest of
    /// the surface. Rules and Restore Defaults live here too — they act on
    /// the taxonomy, so they sit with the other taxonomy actions rather than
    /// competing with the month pill in the header.
    var gridControlsSection: some View {
        // One line when there's room; otherwise the actions take a second
        // line under the filter and sort, which keep their opposite edges.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: AppSpacing.md) {
                kindFilterPills
                categoryActions
                Spacer(minLength: AppSpacing.md)
                sortMenu
            }
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                HStack(alignment: .center, spacing: AppSpacing.md) {
                    kindFilterPills
                    Spacer(minLength: AppSpacing.md)
                    sortMenu
                }
                HStack(alignment: .center, spacing: AppSpacing.md) { categoryActions }
            }
        }
    }

    @ViewBuilder
    var categoryActions: some View {
        PillButton(label: "Add Category", style: .secondary) {
            onAddCategory?()
        }
        utilityPill(icon: "arrow.triangle.branch", label: "Rules") {
            showRules = true
        }
        .help("Auto-categorization rules — run on every new transaction.")
        if viewModel.missingSystemCount > 0 {
            utilityPill(icon: "arrow.counterclockwise", label: "Restore Defaults") {
                viewModel.restoreDefaults()
            }
            .help("Re-add the \(viewModel.missingSystemCount) built-in \(viewModel.missingSystemCount == 1 ? "category" : "categories") you've removed.")
        }
    }

    /// Quiet filled capsule for utility actions — same treatment as the sort
    /// menu on the right of this row, one step below the terracotta Add pill.
    func utilityPill(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: icon)
                    .imageScale(.small)
                    .fontWeight(.regular)
                Text(label)
                    .appLabelStyle()
            }
            .foregroundStyle(Color.appOnSurfaceVariant)
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs + 2)
            .background(Capsule().fill(Color.appSurfaceContainerLow))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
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
        // As many as fit at a readable card width (a fixed four left the
        // amount no room beside its "vs Oct" label in a narrow window).
        let columns = [GridItem(.adaptive(minimum: 200), spacing: AppSpacing.md)]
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
                .autoSummable(
                    id: category.id,
                    // Signed like the ledger — money out negative — so a drag
                    // across income and expense cards nets them.
                    amount: MoneyFormat.decimal(viewModel.categorySpend[category.id]?.currentAmount ?? 0)
                        * (category.kind == .income ? 1 : -1),
                    currency: AppPreferences.displayCurrencyCode
                )
            }
        }
    }
}

// MARK: - Tags

private extension CategoriesView {
    /// Flat tag vocabulary — cross-cutting labels (trips, reimbursables,
    /// projects) that live alongside the category taxonomy. Chips wrap;
    /// right-click renames, "×" deletes (with confirmation, since deleting
    /// strips the tag from its transactions).
    var tagsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(title: "Tags")
            WrapLayout(spacing: AppSpacing.sm) {
                ForEach(viewModel.tags) { tag in
                    TagChip(label: tag.name, onRemove: { pendingTagDelete = tag })
                        .contextMenu {
                            Button("Rename…") {
                                renameTagName = tag.name
                                renamingTag = tag
                            }
                            Button("Delete", role: .destructive) {
                                pendingTagDelete = tag
                            }
                        }
                }
                newTagChip
            }
        }
    }

    /// Dashed-outline chip that matches the TagChip silhouette — the "add"
    /// affordance reads as a ghost of the thing it creates.
    var newTagChip: some View {
        Button {
            showNewTagAlert = true
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "plus")
                    .imageScale(.small)
                    .fontWeight(.medium)
                Text("New Tag")
                    .appLabelStyle()
            }
            .foregroundStyle(Color.appOnSurfaceVariant)
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, AppSpacing.xs)
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.full)
                    .stroke(Color.appOutlineVariant, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.full))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Preview

#Preview("CategoriesView") {
    CategoriesView(viewModel: .preview)
        .frame(width: 900, height: 600)
}

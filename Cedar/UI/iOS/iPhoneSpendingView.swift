#if os(iOS)
import SwiftUI

// MARK: - iPhoneSpendingView
// Where the month's money went and what's left of it: every category once,
// with its limit beside it when it has one. Replaces the separate Budgets
// and Categories tabs, which listed the same categories twice and each left
// out what the other knew. Layout (top → bottom):
//
//   1. Navigation bar — the month, where a title would be (the tab bar names
//      the screen); "+" adds a budget or a category.
//   2. Spending / Income. A horizontal swipe on the summary changes month,
//      the shortcut the bar's chevrons hint at.
//   3. Summary — total, one bar, one sentence (`MonthSpendSummary`).
//   4. Budgets — most used first, so trouble is at the top.
//   5. No budget — the rest, biggest first. Categories nothing went to are
//      folded away behind one row.
//   6. Tags, then a quiet group: Rules, and Restore Defaults when a built-in
//      category has been removed.
//
// Tap a category → its page (`iPhoneCategoryView`); long-press → budget and
// category edits.

struct iPhoneSpendingView: View {
    var viewModel: CategoriesViewModel
    var onAddBudget: () -> Void
    var onAddCategory: () -> Void

    @State private var editingCategory: Category?
    @State private var budgetingCategory: Category?
    @State private var pendingDelete: Category?
    @State private var showsUnused = false
    @State private var showRules = false
    @State private var showNewTagAlert = false
    @State private var newTagName = ""
    @State private var renamingTag: Tag?
    @State private var renameTagName = ""
    @State private var pendingTagDelete: Tag?
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: iPhoneLayout.sectionGap) {
                kindToggle
                summary
                    .contentShape(Rectangle())
                    .highPriorityGesture(monthSwipe)
                categorySections
                tagsSection
                trailingLinks
            }
            .padding(.horizontal, iPhoneLayout.margin)
            .padding(.top, AppSpacing.sm)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.appSurface)
        .iPhoneSoftEdge()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // In the bar, so the month stays in sight while the rows scroll.
            ToolbarItem(placement: .principal) { monthNavigator }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("New Budget", systemImage: "gauge.with.needle", action: onAddBudget)
                    Button("New Category", systemImage: "tag", action: onAddCategory)
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }
        }
        .navigationDestination(for: Category.self) { category in
            iPhoneCategoryView(
                viewModel: viewModel.makeCategoryTransactionsViewModel(for: category),
                onEditCategory: category.isSystem ? nil : { editingCategory = category }
            )
        }
        .onAppear {
            // The phone has no "All": the screen always shows one kind.
            if viewModel.kindFilter == nil { viewModel.kindFilter = .expense }
            viewModel.load()
            #if DEBUG
            if iPhoneDebugRoute.route == "category", let first = viewModel.filteredCategories.first, path.isEmpty {
                path.append(first)
            }
            #endif
        }
        .refreshable { viewModel.load() }
        .sheet(item: $editingCategory, onDismiss: { viewModel.load() }) { category in
            NewCategoryView(viewModel: viewModel.makeEditViewModel(for: category))
        }
        .sheet(item: $budgetingCategory, onDismiss: { viewModel.load() }) { category in
            NewBudgetView(viewModel: viewModel.makeBudgetViewModel(for: category))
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

// MARK: - Controls

private extension iPhoneSpendingView {
    var monthNavigator: some View {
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

    var isIncome: Bool { viewModel.kindFilter == .income }

    /// Swipe left → next month, right → previous. Only a clearly horizontal
    /// drag qualifies, so the page still scrolls under a diagonal flick.
    var monthSwipe: some Gesture {
        DragGesture(minimumDistance: 32, coordinateSpace: .local)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > abs(dy) * 1.5 else { return }
                withAnimation(.snappy(duration: 0.25)) {
                    if dx < 0, viewModel.canGoNext {
                        viewModel.goNextMonth()
                    } else if dx > 0, viewModel.canGoPrevious {
                        viewModel.goPreviousMonth()
                    }
                }
            }
    }

    var kindToggle: some View {
        SegmentedPillPicker<CategoryKind>(
            segments: [
                .init(label: "Spending", value: .expense),
                .init(label: "Income",   value: .income),
            ],
            selection: Binding(
                get: { viewModel.kindFilter ?? .expense },
                set: { viewModel.kindFilter = $0 }
            )
        )
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: - Summary + categories

private extension iPhoneSpendingView {
    var summary: some View {
        MonthSpendSummary(
            label: isIncome ? "Received" : "Spent",
            parts: isIncome ? viewModel.incomeTotalParts : viewModel.expenseTotalParts,
            overview: isIncome ? .empty : viewModel.budgetOverview,
            shares: isIncome ? viewModel.topIncomeDistribution : viewModel.topExpenseDistribution,
            categoryName: { id in viewModel.categories.first { $0.id == id }?.name }
        )
    }

    /// A budget whose category is on screen, paired with it.
    var budgetRows: [(entry: BudgetOverview.Entry, category: Category)] {
        guard !isIncome else { return [] }
        return viewModel.budgetOverview.entries.compactMap { entry in
            viewModel.categories.first { $0.id == entry.budget.categoryId }.map { (entry, $0) }
        }
    }

    /// The categories without a budget row, split by whether anything
    /// happened in them this month.
    var otherCategories: (active: [Category], unused: [Category]) {
        let budgeted = Set(budgetRows.map(\.category.id))
        let rest = viewModel.filteredCategories.filter { !budgeted.contains($0.id) }
        let isActive = { (category: Category) in (viewModel.categorySpend[category.id]?.currentAmount ?? 0) > 0 }
        return (rest.filter(isActive), rest.filter { !isActive($0) })
    }

    @ViewBuilder
    var categorySections: some View {
        let budgets = budgetRows
        let others = otherCategories

        if !budgets.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                iPhoneSectionTitle("Budgets")
                iPhoneRowGroup {
                    ForEach(budgets, id: \.entry.id) { row in
                        categoryRow(row.category, entry: row.entry)
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: AppSpacing.md) {
            iPhoneSectionTitle(budgets.isEmpty ? "By Category" : "No Budget")
            if others.active.isEmpty, budgets.isEmpty {
                Text(isIncome ? "No income in \(viewModel.monthLabel)." : "Nothing spent in \(viewModel.monthLabel).")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            if !others.active.isEmpty || !others.unused.isEmpty {
                iPhoneRowGroup {
                    ForEach(others.active) { categoryRow($0) }
                    if !others.unused.isEmpty {
                        unusedToggle(count: others.unused.count, isOnlyRow: others.active.isEmpty)
                        if showsUnused {
                            ForEach(others.unused) { categoryRow($0) }
                        }
                    }
                }
            }
            if !isIncome, !viewModel.hasBudgets {
                PillButton(label: "Set a budget", style: .secondary, action: onAddBudget)
            }
        }
    }

    func categoryRow(_ category: Category, entry: BudgetOverview.Entry? = nil) -> some View {
        NavigationLink(value: category) {
            SpendingRow(category: category, metric: viewModel.categorySpend[category.id], entry: entry)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if category.kind == .expense {
                Button { budgetingCategory = category } label: {
                    Label(entry == nil ? "Set Budget" : "Edit Budget", systemImage: "gauge.with.needle")
                }
            }
            if !category.isSystem {
                Button { editingCategory = category } label: { Label("Edit Category", systemImage: "pencil") }
            }
            Button(role: .destructive) { pendingDelete = category } label: {
                Label("Delete Category", systemImage: "trash")
            }
        }
    }

    /// `isOnlyRow`: the line above already said nothing happened, so the row
    /// just offers the categories.
    func unusedToggle(count: Int, isOnlyRow: Bool) -> some View {
        let label = isOnlyRow ? "\(count) categories" : "\(count) with nothing \(isIncome ? "received" : "spent")"
        return Button {
            withAnimation(.snappy(duration: 0.25)) { showsUnused.toggle() }
        } label: {
            HStack {
                Text(label)
                    .font(.appCaption)
                Spacer(minLength: AppSpacing.sm)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(showsUnused ? 180 : 0))
            }
            .foregroundStyle(Color.appOnSurfaceVariant)
            .padding(AppSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(showsUnused ? "Expanded" : "Collapsed")
    }
}

// MARK: - Tags + links

private extension iPhoneSpendingView {
    var tagsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            iPhoneSectionTitle("Tags")
            WrapLayout(spacing: AppSpacing.sm) {
                ForEach(viewModel.tags) { tag in
                    TagChip(label: tag.name)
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
                Button { showNewTagAlert = true } label: {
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
    }

    var trailingLinks: some View {
        iPhoneRowGroup {
            iPhoneDisclosureRow(icon: "arrow.triangle.branch", label: "Rules", action: { showRules = true })
            if viewModel.missingSystemCount > 0 {
                iPhoneDisclosureRow(
                    icon: "arrow.counterclockwise",
                    label: "Restore Defaults",
                    value: "\(viewModel.missingSystemCount)",
                    action: { viewModel.restoreDefaults() }
                )
            }
        }
    }
}
#endif

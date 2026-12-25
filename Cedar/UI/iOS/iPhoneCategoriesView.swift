#if os(iOS)
import SwiftUI

// MARK: - iPhoneCategoriesView
// Where the money went, by category — a core screen, so it gets a tab.
// Layout (top → bottom):
//
//   1. No page title (the tab bar names the screen); "+" adds a category,
//      the sort glyph opens the sort menu.
//   2. Month navigator. The chevrons are the visible affordance; a
//      horizontal swipe anywhere on the month's summary (toggle + share
//      section) is the shortcut they hint at.
//   3. Expense / Income toggle. One control drives both the share section
//      and the grid — the desktop's two side-by-side panels plus a separate
//      All/Expense/Income filter collapse into this.
//   4. Share section — total, stacked bar, legend, on the page surface.
//   5. Two-column grid of category cards. Tap → the category's ledger;
//      long-press → Edit / Delete.
//   6. Tags — the flat vocabulary, as chips.
//   7. A quiet trailing group: Rules, and Restore Defaults when any
//      built-in category has been removed.

struct iPhoneCategoriesView: View {
    var viewModel: CategoriesViewModel
    var onAddCategory: () -> Void

    @State private var editingCategory: Category?
    @State private var pendingDelete: Category?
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
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    monthRow
                    kindToggle
                }
                VStack(alignment: .leading, spacing: iPhoneLayout.sectionGap) {
                    shareSection
                }
                .contentShape(Rectangle())
                .highPriorityGesture(monthSwipe)
                grid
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
            ToolbarItemGroup(placement: .primaryAction) {
                sortMenu
                Button("New Category", systemImage: "plus", action: onAddCategory)
            }
        }
        .navigationDestination(for: Category.self) { category in
            iPhoneCategoryView(
                viewModel: viewModel.makeCategoryTransactionsViewModel(for: category),
                onEditCategory: category.isSystem ? nil : { editingCategory = category }
            )
        }
        .onAppear {
            // The phone has no "All" — the grid always shows one kind.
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

private extension iPhoneCategoriesView {
    var monthRow: some View {
        MonthNavigator(
            monthLabel: viewModel.monthLabel,
            options: viewModel.availableMonths,
            canGoPrevious: viewModel.canGoPrevious,
            canGoNext: viewModel.canGoNext,
            onPrevious: { viewModel.goPreviousMonth() },
            onNext: { viewModel.goNextMonth() },
            onSelect: { viewModel.selectMonth($0) }
        )
        .frame(maxWidth: .infinity, alignment: .center)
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
                .init(label: "Expenses", value: .expense),
                .init(label: "Income",   value: .income),
            ],
            selection: Binding(
                get: { viewModel.kindFilter ?? .expense },
                set: { viewModel.kindFilter = $0 }
            )
        )
        .frame(maxWidth: .infinity, alignment: .center)
    }

    var sortMenu: some View {
        Menu {
            Picker("Sort", selection: Binding(
                get: { viewModel.sortOption },
                set: { viewModel.sortOption = $0 }
            )) {
                ForEach(CategorySortOption.allCases) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
    }
}

// MARK: - Share + grid

private extension iPhoneCategoriesView {
    var shareSection: some View {
        CategoryShareSection(
            title: isIncome ? "Top Income" : "Top Expenses",
            items: isIncome ? viewModel.topIncomeDistribution : viewModel.topExpenseDistribution,
            totalLabel: viewModel.periodTotalLabel,
            totalFormatted: isIncome ? viewModel.incomeTotalFormatted : viewModel.expenseTotalFormatted,
            emptyMessage: isIncome
                ? "Tag a few inflows to surface income sources."
                : "Tag a few expenses to surface where it goes."
        )
    }

    var grid: some View {
        let columns = [GridItem(.flexible(), spacing: AppSpacing.sm + 4), GridItem(.flexible(), spacing: AppSpacing.sm + 4)]
        return LazyVGrid(columns: columns, spacing: AppSpacing.sm + 4) {
            ForEach(viewModel.filteredCategories) { category in
                NavigationLink(value: category) {
                    CategoryTaxonomyCard(
                        category: category,
                        spendMetric: viewModel.categorySpend[category.id],
                        showsKindBadge: false
                    )
                    .contentShape(RoundedRectangle(cornerRadius: AppRadius.xl))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if !category.isSystem {
                        Button { editingCategory = category } label: { Label("Edit", systemImage: "pencil") }
                    }
                    Button(role: .destructive) { pendingDelete = category } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
    }
}

// MARK: - Tags + links

private extension iPhoneCategoriesView {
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

import SwiftUI

// MARK: - CategoriesView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. "Monthly Growth" serif headline
//   2. Hero two-column: shared BudgetHealthRings (left) | stats (right)
//   3. Tapered branch divider
//   4. "Allocation Ledger" section: serif header + current period + 3-column grid of CategoryCards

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
                heroSection
                taperedDivider
                allocationLedgerSection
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
        Text("Monthly Growth")
            .font(.appHeadline)
            .foregroundStyle(Color.appOnSurface)
    }
}

// MARK: - Hero Section

private extension CategoriesView {
    var heroSection: some View {
        HStack(alignment: .center, spacing: AppSpacing.xxl) {
            // Left: shared budget-health rings used on Dashboard too.
            BudgetHealthRings(
                slices: viewModel.treeRingSlices,
                centerLabel: viewModel.totalSpendFormatted,
                size: 260
            )

            // Right: health & growth stats
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                heroStat(
                    label: "Health Score",
                    value: viewModel.healthScore.map { "\($0)" },
                    suffix: "/100"
                )
                heroStat(
                    label: "Growth Index",
                    value: viewModel.growthIndex.map { $0 >= 0 ? "+\($0)%" : "\($0)%" },
                    suffix: nil
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // value: nil → shows an em dash placeholder
    // suffix: shown only when value is non-nil
    func heroStat(label: String, value: String?, suffix: String?) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value ?? "—")
                    .font(.appHeadline)
                    .foregroundStyle(value != nil ? Color.appPrimary : Color.appOutlineVariant)
                if let suffix, value != nil {
                    Text(suffix)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
        }
    }
}

// MARK: - Tapered Divider

private extension CategoriesView {
    var taperedDivider: some View {
        Rectangle()
            .fill(LinearGradient(
                colors: [.clear, Color.appTertiaryFixedDim, .clear],
                startPoint: .leading,
                endPoint: .trailing
            ))
            .frame(height: 1)
    }
}

// MARK: - Allocation Ledger

private extension CategoriesView {
    var currentPeriodLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: Date()).uppercased()
    }

    var allocationLedgerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("Allocation Ledger")
                        .font(.appHeadlineSm)
                        .foregroundStyle(Color.appOnSurface)
                    Text("Current Period: \(currentPeriodLabel)")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
                Spacer()
                HStack(spacing: AppSpacing.md) {
                    // Only surfaces when one or more built-in defaults are missing.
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
                    Button { /* Phase 1B-v */ } label: {
                        Text("Manage Budget →")
                            .appLabelStyle()
                            .foregroundStyle(Color.appPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }

            let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
            LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                ForEach(viewModel.categoryRows) { row in
                    CategoryCard(
                        category: row.category,
                        summary: row.summary,
                        // System categories cannot be edited (their identity is
                        // fixed) but they can be deleted — the user can re-add
                        // them later via "Restore Defaults" above.
                        onEdit: row.category.isSystem ? nil : { editingCategory = row.category },
                        onDelete: { pendingDelete = row.category }
                    )
                }
                AddCategoryCard(action: { onAddCategory?() })
            }
        }
    }
}

// MARK: - Preview

#Preview("CategoriesView") {
    CategoriesView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

import SwiftUI

// MARK: - BudgetsView
// Budget-planning surface.
// Layout (top→bottom):
//   1. "Monthly Budget" header
//   2. What's left of the monthly budgets together, over one bar
//   3. Tapered branch divider
//   4. "Allocation Ledger" — only categories with a live budget, or an
//      elegant empty state when none exist.

struct BudgetsView: View {
    @State private var viewModel: BudgetsViewModel
    @State private var editingRow: CategoryBudgetRow?
    @State private var pendingDelete: CategoryBudgetRow?
    /// The budget whose spending is open in the drill-in sheet.
    @State private var viewingRow: CategoryBudgetRow?
    var onAddBudget: (() -> Void)?

    init(viewModel: BudgetsViewModel, onAddBudget: (() -> Void)? = nil) {
        _viewModel = State(initialValue: viewModel)
        self.onAddBudget = onAddBudget
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                headerSection
                // Nothing to total without a monthly budget: a weekly or custom
                // one runs on its own clock and has its own card below.
                if viewModel.overview.total != nil {
                    BudgetTotalSummary(
                        overview: viewModel.overview,
                        size: .page,
                        categoryName: { id in
                            viewModel.categoryRows.first { $0.category.id == id }?.category.name
                        }
                    )
                }
                TaperedBranchDivider()
                allocationLedgerSection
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
        .sheet(item: $viewingRow, onDismiss: { viewModel.load() }) { row in
            CategoryTransactionsView(viewModel: viewModel.makeCategoryTransactionsViewModel(for: row))
        }
        .sheet(item: $editingRow, onDismiss: { viewModel.load() }) { row in
            NewBudgetView(viewModel: viewModel.makeEditViewModel(for: row.budget))
        }
        .alert(
            "Delete this budget?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { row in
            Button("Delete", role: .destructive) {
                viewModel.deleteBudget(row.budget.id)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { row in
            Text("The budget for \(row.category.name) will be removed. Transactions in this category remain unchanged.")
        }
    }
}

// MARK: - Header

private extension BudgetsView {
    var headerSection: some View {
        HStack(alignment: .bottom) {
            Text("Monthly Budget")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)
            Spacer()
            if viewModel.hasBudgets {
                PillButton(label: "Add Budget", style: .secondary) {
                    onAddBudget?()
                }
            }
        }
    }
}

// MARK: - Allocation Ledger

private extension BudgetsView {
    var currentPeriodLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: Date()).uppercased()
    }

    var allocationLedgerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Allocation Ledger")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appOnSurface)
                Text("Current Period: \(currentPeriodLabel)")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            if viewModel.hasBudgets {
                // As many as fit at a readable width — a fixed three squeezed
                // each card in a narrow window.
                let columns = [GridItem(.adaptive(minimum: 240), spacing: AppSpacing.md)]
                LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                    ForEach(viewModel.categoryRows) { row in
                        BudgetCard(
                            category: row.category,
                            entry: row.entry,
                            onEdit: { editingRow = row },
                            onDelete: { pendingDelete = row }
                        )
                        // Whole-card tap shows what the budget is made of —
                        // the hover edit/delete buttons sit above it and win.
                        .contentShape(RoundedRectangle(cornerRadius: AppRadius.xl))
                        .onTapGesture { viewingRow = row }
                        .autoSummable(
                            id: row.id,
                            amount: row.entry.pace.spent,
                            currency: AppPreferences.displayCurrencyCode
                        )
                    }
                }
            } else {
                emptyAllocationState
            }
        }
    }

    /// One short line, then the action (docs/product.md — empty states are
    /// CTAs). A bare button reads as a broken screen.
    var emptyAllocationState: some View {
        VStack(spacing: AppSpacing.md) {
            Text("Set a limit for a category to see what's left here.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
            PillButton(label: "Add Budget", style: .secondary, size: .large) {
                onAddBudget?()
            }
            .padding(.top, AppSpacing.xs)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xxl)
    }
}

// MARK: - Preview

#Preview("BudgetsView") {
    BudgetsView(viewModel: .preview)
        .frame(width: 900, height: 900)
}

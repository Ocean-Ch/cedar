import SwiftUI

// MARK: - BudgetsView
// Budget-planning surface. Hero rings render utilization (spent / budgeted)
// so the visual is data-driven — empty when no budgets exist instead of
// showing a misleading distribution.
// Layout (top→bottom):
//   1. "Monthly Growth" header
//   2. Hero two-column: utilization rings (left) | health + growth stats (right)
//   3. Tapered branch divider
//   4. "Allocation Ledger" — only categories with a live budget, or an
//      elegant empty state when none exist.

struct BudgetsView: View {
    @State private var viewModel: BudgetsViewModel
    @State private var editingRow: CategoryBudgetRow?
    @State private var pendingDelete: CategoryBudgetRow?
    var onAddBudget: (() -> Void)?

    init(viewModel: BudgetsViewModel, onAddBudget: (() -> Void)? = nil) {
        _viewModel = State(initialValue: viewModel)
        self.onAddBudget = onAddBudget
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                headerSection
                heroSection
                TaperedBranchDivider()
                allocationLedgerSection
            }
            .padding(AppSpacing.xl)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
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
            Text("Monthly Growth")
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

// MARK: - Hero Section

private extension BudgetsView {
    var heroSection: some View {
        HStack(alignment: .center, spacing: AppSpacing.xxl) {
            BudgetHealthRings(
                slices: viewModel.treeRingSlices,
                centerLabel: viewModel.hasBudgets ? viewModel.overallUtilizationFormatted : "0%",
                size: 260,
                mode: .utilization,
                centerSubLabel: viewModel.hasBudgets ? "USED" : nil
            )

            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                if viewModel.hasBudgets && !viewModel.totalBudgetCaption.isEmpty {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Text("This Month")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                        Text(viewModel.totalBudgetCaption)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                            .monospacedDigit()
                    }
                }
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
                let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
                LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                    ForEach(viewModel.categoryRows) { row in
                        CategoryCard(
                            category: row.category,
                            summary: row.summary,
                            onEdit: { editingRow = row },
                            onDelete: { pendingDelete = row },
                            editLabel: "Edit budget",
                            deleteLabel: "Delete budget"
                        )
                    }
                }
            } else {
                emptyAllocationState
            }
        }
    }

    var emptyAllocationState: some View {
        VStack(spacing: AppSpacing.md) {
            Text("No budgets yet.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
            PillButton(label: "Add Budget", style: .secondary, size: .large) {
                onAddBudget?()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xxl * 1.5)
    }
}

// MARK: - Preview

#Preview("BudgetsView") {
    BudgetsView(viewModel: .preview)
        .frame(width: 900, height: 900)
}

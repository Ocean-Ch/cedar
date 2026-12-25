#if os(iOS)
import SwiftUI

// MARK: - iPhoneBudgetsView
// Budget planning on the phone. The rings are the strongest visual in the
// app and carry the page; everything else stays quiet beneath them.
//
//   1. No page title (the tab bar names the screen); "+" adds a budget.
//   2. Utilization rings, centered, full width.
//   3. This Month · Pace, side by side.
//   4. Allocation — a two-column grid of compact tiles, one per budgeted
//      category, so several budgets read at a glance. Tap → what
//      the budget was spent on; long-press → Edit / Delete.

struct iPhoneBudgetsView: View {
    var viewModel: BudgetsViewModel
    var onAddBudget: () -> Void

    @State private var editingRow: CategoryBudgetRow?
    @State private var viewingRow: CategoryBudgetRow?
    @State private var pendingDelete: CategoryBudgetRow?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: iPhoneLayout.sectionGap) {
                hero
                allocation
            }
            .padding(.horizontal, iPhoneLayout.margin)
            .padding(.top, AppSpacing.sm)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.appSurface)
        .iPhoneSoftEdge()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Budget", systemImage: "plus", action: onAddBudget)
            }
        }
        .navigationDestination(item: $viewingRow) { row in
            iPhoneCategoryView(viewModel: viewModel.makeCategoryTransactionsViewModel(for: row))
        }
        .onAppear { viewModel.load() }
        .refreshable { viewModel.load() }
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

// MARK: - Hero

private extension iPhoneBudgetsView {
    var hero: some View {
        VStack(spacing: AppSpacing.lg) {
            BudgetHealthRings(
                slices: viewModel.treeRingSlices,
                centerLabel: viewModel.hasBudgets ? viewModel.overallUtilizationFormatted : "0%",
                size: 220,
                mode: .utilization,
                centerSubLabel: viewModel.hasBudgets ? "USED" : nil
            )
            .frame(maxWidth: .infinity)

            if viewModel.hasBudgets {
                HStack(alignment: .top, spacing: AppSpacing.xl) {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Text("This Month")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                        Text(viewModel.totalBudgetCaption)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: AppSpacing.md)
                    stat(
                        label: "Pace",
                        value: viewModel.paceDelta.map(paceValueText) ?? "—",
                        suffix: viewModel.paceDelta.flatMap(paceSuffixText),
                        tint: .appPrimary
                    )
                }
            }
        }
    }

    func stat(label: String, value: String, suffix: String?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.appHeadlineSm)
                    .foregroundStyle(tint)
                    .monospacedDigit()
                    .lineLimit(1)
                if let suffix {
                    Text(suffix)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .lineLimit(1)
                }
            }
        }
    }

    // Within 5pp of where the month is — close enough to read as "on track".
    func paceValueText(_ delta: Int) -> String {
        if abs(delta) < 5 { return "On track" }
        // Unsigned: the suffix says which way ("7% under plan", not the
        // double negative "−7% under plan").
        return "\(abs(delta))%"
    }

    func paceSuffixText(_ delta: Int) -> String? {
        guard abs(delta) >= 5 else { return nil }
        return delta > 0 ? "over plan" : "under plan"
    }
}

// MARK: - Allocation

private extension iPhoneBudgetsView {
    var periodLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: Date())
    }

    var allocation: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            iPhoneSectionTitle("Allocation") {
                Text(periodLabel)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            if viewModel.hasBudgets {
                let columns = [GridItem(.flexible(), spacing: AppSpacing.sm + 4), GridItem(.flexible(), spacing: AppSpacing.sm + 4)]
                LazyVGrid(columns: columns, spacing: AppSpacing.sm + 4) {
                    ForEach(viewModel.categoryRows) { row in
                        Button { viewingRow = row } label: {
                            BudgetTile(category: row.category, summary: row.summary)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { editingRow = row } label: { Label("Edit Budget", systemImage: "pencil") }
                            Button(role: .destructive) { pendingDelete = row } label: { Label("Delete Budget", systemImage: "trash") }
                        }
                    }
                }
            } else {
                PillButton(label: "Add Budget", style: .secondary, size: .large, action: onAddBudget)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AppSpacing.xxl)
            }
        }
    }
}
#endif

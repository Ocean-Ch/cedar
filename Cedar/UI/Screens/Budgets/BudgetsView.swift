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

    init(viewModel: BudgetsViewModel) {
        _viewModel = State(initialValue: viewModel)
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
    }
}

// MARK: - Header

private extension BudgetsView {
    var headerSection: some View {
        Text("Monthly Growth")
            .font(.appHeadline)
            .foregroundStyle(Color.appOnSurface)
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

// MARK: - Tapered Divider

private extension BudgetsView {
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

private extension BudgetsView {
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
                if viewModel.hasBudgets {
                    Button { /* Phase 1B-v */ } label: {
                        Text("Manage Budget →")
                            .appLabelStyle()
                            .foregroundStyle(Color.appPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if viewModel.hasBudgets {
                let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
                LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                    ForEach(viewModel.categoryRows) { row in
                        CategoryCard(
                            category: row.category,
                            summary: row.summary
                        )
                    }
                }
            } else {
                emptyAllocationState
            }
        }
    }

    /// Restraint over decoration — the section header already explains the
    /// surface, the 0% rings already telegraph the state. A single capsule
    /// CTA in generous whitespace reads as intentional, not barren.
    var emptyAllocationState: some View {
        Button { /* Phase 1B-v — wire to NewBudgetView */ } label: {
            Text("Set your first budget")
                .font(.appBody)
                .foregroundStyle(Color.appOnPrimary)
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.sm + 2)
                .background(Color.appPrimary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xxl * 1.5)
    }
}

// MARK: - Preview

#Preview("BudgetsView") {
    BudgetsView(viewModel: .preview)
        .frame(width: 900, height: 900)
}

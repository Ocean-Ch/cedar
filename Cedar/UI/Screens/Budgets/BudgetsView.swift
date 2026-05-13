import SwiftUI

// MARK: - BudgetsView
// Owns the budget-planning surface — moved out of the Categories tab so the
// taxonomy and the allocation plan are distinct screens. Layout (top→bottom):
//   1. "Monthly Growth" header
//   2. Hero two-column: distribution rings (left) | health + growth stats (right)
//   3. Tapered branch divider
//   4. "Allocation Ledger" section: CategoryCard grid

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
                centerLabel: viewModel.totalSpendFormatted,
                size: 260
            )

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
                Button { /* Phase 1B-v */ } label: {
                    Text("Manage Budget →")
                        .appLabelStyle()
                        .foregroundStyle(Color.appPrimary)
                }
                .buttonStyle(.plain)
            }

            let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
            LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                ForEach(viewModel.categoryRows) { row in
                    CategoryCard(
                        category: row.category,
                        summary: row.summary
                    )
                }
            }
        }
    }
}

// MARK: - Preview

#Preview("BudgetsView") {
    BudgetsView(viewModel: .preview)
        .frame(width: 900, height: 900)
}

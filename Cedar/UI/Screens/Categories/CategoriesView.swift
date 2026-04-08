import SwiftUI

// MARK: - CategoriesView
// Content-area only. The sidebar and toolbar live in ContentView — do not add them here.
// Layout (top to bottom):
//   1. "Monthly Growth" serif headline
//   2. Hero two-column: TreeRingChart (left ~40%) | editorial copy + stats (right ~60%)
//   3. "Allocation Ledger" section: SectionHeader + 3-column grid of CategoryCards
//   4. "Growth Archetype" full-width dark panel

struct CategoriesView: View {
    @State private var viewModel: CategoriesViewModel

    init(viewModel: CategoriesViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                headerSection
                heroSection
                allocationLedgerSection
                growthArchetypePanel
            }
            .padding(AppSpacing.xl)
        }
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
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
        HStack(alignment: .top, spacing: AppSpacing.xl) {
            // Left: TreeRingChart (~40%)
            TreeRingChart(
                slices: viewModel.treeRingSlices,
                centerLabel: viewModel.totalSpendFormatted
            )
            .frame(height: 280)
            .frame(maxWidth: .infinity)

            // Right: editorial copy + health stats (~60%)
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Text("Your financial forest is deepening.")
                    .font(.appHeadlineItalic)
                    .foregroundStyle(Color.appOnSurface)

                Text("Each category represents a deliberate allocation — a branch in your wealth structure. The rings reflect your spending patterns this month, revealing where your resources flow and where growth opportunities remain.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: AppSpacing.xl) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Health Score")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                        Text("82")
                            .font(.appTitle)
                            .foregroundStyle(Color.appOnSurface)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Growth Index")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                        Text("+4.2%")
                            .font(.appTitle)
                            .foregroundStyle(Color.appPrimary)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1)
        }
    }
}

// MARK: - Allocation Ledger

private extension CategoriesView {
    var allocationLedgerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            SectionHeader(
                title: "Allocation Ledger",
                actionLabel: "Manage Budget →",
                onAction: { /* Phase 1B-v */ }
            )

            let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
            LazyVGrid(columns: columns, spacing: AppSpacing.md) {
                ForEach(viewModel.categoryRows) { row in
                    CategoryCard(category: row.category, summary: row.summary)
                }
                AddCategoryCard(action: { /* Phase 1B-v */ })
            }
        }
    }
}

// MARK: - Growth Archetype Panel

private extension CategoriesView {
    var growthArchetypePanel: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Growth Archetype")
                .appLabelStyle()
                .foregroundStyle(Color.appOnPrimary.opacity(0.6))

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                Text("You are a")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnPrimary.opacity(0.85))

                Text("Steady Oak.")
                    .font(.appDisplayLgItalic)
                    .foregroundStyle(Color.appOnPrimary)
            }

            Text("Methodical and resilient, you build wealth through consistent, disciplined allocation. Your spending reflects long-term thinking — each decision a ring in your financial tree, layered with intention and purpose.")
                .font(.appBody)
                .foregroundStyle(Color.appOnPrimary.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.xl)
        .background(Color.appPrimaryContainer)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}

// MARK: - Preview

#Preview("CategoriesView") {
    CategoriesView(viewModel: .preview)
        .frame(width: 800, height: 900)
}

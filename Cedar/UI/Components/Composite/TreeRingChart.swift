import SwiftUI

// MARK: - TreeRingSlice

struct TreeRingSlice: Identifiable {
    let id = UUID()
    let label: String
    /// Interpretation depends on the host chart's `mode`:
    /// • `.distribution` — absolute amount; trim = value / sum(values).
    /// • `.utilization`  — ratio (0…1+); trim = min(value, 1.0). Values > 1
    ///   represent over-budget — the slice trims to full and is rendered in
    ///   the slice's own color (callers typically pass `.appError` for those).
    let value: Double
    let color: Color
}

// MARK: - TreeRingMode

enum TreeRingMode {
    /// Each ring's arc length = its share of the total. Used on Categories
    /// for "where money went."
    case distribution
    /// Each ring's arc length = `min(slice.value, 1)`. Used on the dashboard
    /// "Budget Health" card so each ring reads as one category's utilization.
    case utilization
}

// MARK: - TreeRingChart
// Signature component. Concentric rings, outermost = first slice.
// Center: aggregate total / utilization in Display serif.
// Background: repeating radial gradient tree-ring texture (3% opacity).

struct TreeRingChart: View {
    let slices: [TreeRingSlice]
    var centerLabel: String = ""
    var mode: TreeRingMode = .distribution
    /// Label shown below the center number — "TOTAL SPENT" by default. Callers
    /// using `.utilization` typically pass "USED" or leave empty.
    var centerSubLabel: String? = nil

    // Ring geometry. Rings fill the band between the outer edge and a clear
    // centre hole (`centerHoleFraction` of the diameter) so the centre label
    // never collides with the innermost ring — however many rings there are,
    // however small the chart. Stroke and gap shrink together when the band
    // is too tight for the full-size stroke.
    private let maxLineWidth: CGFloat = 14
    private let centerHoleFraction: CGFloat = 0.26

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let totalValue = slices.reduce(0) { $0 + $1.value }

            let geometry = ringGeometry(size: size, count: slices.count)

            ZStack {
                // Radial tree-ring texture background
                Circle()
                    .fill(treeRingGradient(size: size))
                    .frame(width: size, height: size)
                    .position(center)

                // Rings — outermost first
                ForEach(Array(slices.enumerated()), id: \.offset) { index, slice in
                    let radius = geometry.radius(for: index)
                    let ratio = ringRatio(for: slice, totalValue: totalValue)

                    Circle()
                        .trim(from: 0, to: ratio)
                        .stroke(
                            slice.color,
                            style: StrokeStyle(lineWidth: geometry.lineWidth, lineCap: .round)
                        )
                        .frame(width: radius * 2, height: radius * 2)
                        .rotationEffect(.degrees(-90))
                        .position(center)

                    // Track ring (full circle, dimmed)
                    Circle()
                        .stroke(
                            slice.color.opacity(0.12),
                            style: StrokeStyle(lineWidth: geometry.lineWidth)
                        )
                        .frame(width: radius * 2, height: radius * 2)
                        .position(center)
                }

                // Center label — sized to the hole, so it shrinks with the chart.
                VStack(spacing: 2) {
                    Text(centerLabel)
                        .font(.appSerifFitted(size * 0.11))
                        .foregroundStyle(Color.appOnSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)

                    if !slices.isEmpty, let sub = centerSubLabel ?? defaultCenterSubLabel {
                        Text(sub)
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                }
                .position(center)
            }
        }
    }

    private var defaultCenterSubLabel: String? {
        switch mode {
        case .distribution: return "TOTAL SPENT"
        case .utilization:  return "USED"
        }
    }

    private func ringRatio(for slice: TreeRingSlice, totalValue: Double) -> Double {
        switch mode {
        case .distribution:
            return totalValue > 0 ? slice.value / totalValue : 0
        case .utilization:
            return min(max(slice.value, 0), 1.0)
        }
    }

    // MARK: - Radius calculation
    // Outermost ring (index 0) has the largest radius. The band available to
    // rings is the space between the outer edge and the centre hole; each
    // ring takes an equal slot of it, stroke at 70% of the slot, capped at
    // the full-size stroke.

    private struct RingGeometry {
        let outerRadius: CGFloat
        let step: CGFloat
        let lineWidth: CGFloat
        func radius(for index: Int) -> CGFloat {
            outerRadius - (lineWidth / 2) - CGFloat(index) * step
        }
    }

    private func ringGeometry(size: CGFloat, count: Int) -> RingGeometry {
        let outerRadius = size / 2
        let holeRadius = size * centerHoleFraction
        let band = max(outerRadius - holeRadius, 0)
        let slots = CGFloat(max(count, 1))
        let fullStep = maxLineWidth / 0.7
        let step = min(fullStep, band / slots)
        return RingGeometry(outerRadius: outerRadius, step: step, lineWidth: step * 0.7)
    }

    // MARK: - Radial tree-ring texture
    // Mimics the CSS: repeating-radial-gradient(circle, transparent 15px, rgba(23,49,36,0.03) 15px 16px)

    private func treeRingGradient(size: CGFloat) -> some ShapeStyle {
        // SwiftUI doesn't support repeating radial gradients natively;
        // approximate with a very subtle radial gradient from clear to near-clear.
        RadialGradient(
            colors: [
                Color.appPrimary.opacity(0.04),
                Color.clear,
                Color.appPrimary.opacity(0.03),
                Color.clear,
                Color.appPrimary.opacity(0.02),
            ],
            center: .center,
            startRadius: 0,
            endRadius: size / 2
        )
    }
}

// MARK: - Default ring color cycle

extension TreeRingChart {
    // `nonisolated` because this is a pure palette helper — it only reads the
    // nonisolated `Theme.current` tokens. Without this it inherits `View`'s
    // `@MainActor` isolation and can't be called from nonisolated contexts
    // (e.g. CategoriesViewModel's synchronous helpers) under Swift 6.
    nonisolated static func defaultColors(for count: Int) -> [Color] {
        let palette: [Color] = [
            .appPrimary,
            .appSecondary,
            .appTertiary,
            .appPrimaryFixed,
            .appSecondaryContainer,
            .appTertiaryFixed,
        ]
        return (0..<count).map { palette[$0 % palette.count] }
    }

    /// Canonical slice builder. Used by both Dashboard and Categories so the
    /// rings render the same palette in both contexts — the per-category hex
    /// is intentionally *not* used here; the rings are a thematic synthesis,
    /// not a category-identity surface.
    static func makeSlices(
        from spending: [GetSpendingByCategoryUseCase.CategorySpending]
    ) -> [TreeRingSlice] {
        let colors = defaultColors(for: spending.count)
        return zip(spending, colors).map { item, color in
            TreeRingSlice(
                label: item.category.name,
                value: NSDecimalNumber(decimal: item.amount).doubleValue,
                color: color
            )
        }
    }

    /// Builds utilization slices for the Dashboard "Budget Health" ring. Each
    /// slice's value is `spent / budgeted` (0…1+). Over-budget categories use
    /// the error color so the ring reads at a glance.
    /// Slices are returned ordered by descending utilization so the
    /// most-burdened budget rides the outer ring — the eye lands there first.
    static func makeUtilizationSlices(
        from summaries: [BudgetSummary],
        nameResolver: (UUID) -> String
    ) -> [TreeRingSlice] {
        let sorted = summaries.sorted { lhs, rhs in
            NSDecimalNumber(decimal: lhs.percentUsed).doubleValue >
            NSDecimalNumber(decimal: rhs.percentUsed).doubleValue
        }
        let colors = defaultColors(for: sorted.count)
        return zip(sorted, colors).map { summary, color in
            let progress = NSDecimalNumber(decimal: summary.percentUsed).doubleValue
            let resolved = summary.isOverBudget ? Color.appError : color
            return TreeRingSlice(
                label: nameResolver(summary.budget.categoryId),
                value: progress,
                color: resolved
            )
        }
    }
}

// MARK: - BudgetHealthRings
// Shared ring visualization used across Dashboard and Categories.
// Empty state: show three neutral placeholder rings + "0%" center label.

struct BudgetHealthRings: View {
    let slices: [TreeRingSlice]
    let centerLabel: String
    var size: CGFloat = 230
    var mode: TreeRingMode = .distribution
    var centerSubLabel: String? = nil

    var body: some View {
        TreeRingChart(
            slices: displaySlices,
            centerLabel: displayCenterLabel,
            mode: mode,
            centerSubLabel: centerSubLabel
        )
        .frame(width: size, height: size)
    }

    private var displaySlices: [TreeRingSlice] {
        if !slices.isEmpty {
            return slices
        }

        // Empty state still hints at the palette the user will see once
        // categories carry spend — uses the same themed palette as live data
        // so the rings match the Budgets screen colour-wise even when idle.
        let colors = TreeRingChart.defaultColors(for: 3)
        return colors.enumerated().map { offset, color in
            TreeRingSlice(label: "Placeholder \(offset + 1)", value: 0, color: color)
        }
    }

    private var displayCenterLabel: String {
        slices.isEmpty ? "0%" : centerLabel
    }
}

// MARK: - Preview

#Preview("TreeRingChart") {
    let slices: [TreeRingSlice] = [
        TreeRingSlice(label: "Essentials", value: 64, color: .appPrimary),
        TreeRingSlice(label: "Growth", value: 22, color: .appSecondary),
        TreeRingSlice(label: "Leisure", value: 14, color: .appTertiary),
    ]

    TreeRingChart(slices: slices, centerLabel: "$4,280")
        .frame(width: 240, height: 240)
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

#Preview("BudgetHealthRings") {
    VStack(spacing: AppSpacing.xl) {
        BudgetHealthRings(
            slices: [
                TreeRingSlice(label: "Essentials", value: 64, color: .appPrimary),
                TreeRingSlice(label: "Growth", value: 22, color: .appSecondary),
                TreeRingSlice(label: "Leisure", value: 14, color: .appTertiary),
            ],
            centerLabel: "$2,480"
        )

        BudgetHealthRings(
            slices: [],
            centerLabel: "$0"
        )
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

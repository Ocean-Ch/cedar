import SwiftUI

// MARK: - TreeRingSlice

struct TreeRingSlice: Identifiable {
    let id = UUID()
    let label: String
    let value: Double
    let color: Color
}

// MARK: - TreeRingChart
// Signature component. Concentric rings, outermost = first slice.
// Center: aggregate total in Display serif.
// Background: repeating radial gradient tree-ring texture (3% opacity).

struct TreeRingChart: View {
    let slices: [TreeRingSlice]
    var centerLabel: String = ""

    // Ring geometry
    private let lineWidth: CGFloat = 14
    private let ringGap: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let totalValue = slices.reduce(0) { $0 + $1.value }

            ZStack {
                // Radial tree-ring texture background
                Circle()
                    .fill(treeRingGradient(size: size))
                    .frame(width: size, height: size)
                    .position(center)

                // Rings — outermost first
                ForEach(Array(slices.enumerated()), id: \.offset) { index, slice in
                    let radius = ringRadius(for: index, totalCount: slices.count, size: size)
                    let ratio = totalValue > 0 ? slice.value / totalValue : 0

                    Circle()
                        .trim(from: 0, to: ratio)
                        .stroke(
                            slice.color,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .frame(width: radius * 2, height: radius * 2)
                        .rotationEffect(.degrees(-90))
                        .position(center)

                    // Track ring (full circle, dimmed)
                    Circle()
                        .stroke(
                            slice.color.opacity(0.12),
                            style: StrokeStyle(lineWidth: lineWidth)
                        )
                        .frame(width: radius * 2, height: radius * 2)
                        .position(center)
                }

                // Center label
                VStack(spacing: 2) {
                    Text(centerLabel)
                        .font(.appHeadlineSm)
                        .foregroundStyle(Color.appOnSurface)

                    if !slices.isEmpty {
                        Text("TOTAL SPENT")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                }
                .position(center)
            }
        }
    }

    // MARK: - Radius calculation
    // Outermost ring (index 0) has the largest radius.

    private func ringRadius(for index: Int, totalCount: Int, size: CGFloat) -> CGFloat {
        let maxRadius = (size / 2) - (lineWidth / 2)
        let step = lineWidth + ringGap
        return maxRadius - CGFloat(index) * step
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
    static func defaultColors(for count: Int) -> [Color] {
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
}

// MARK: - BudgetHealthRings
// Shared ring visualization used across Dashboard and Categories.
// Empty state: show three neutral placeholder rings + "0%" center label.

struct BudgetHealthRings: View {
    let slices: [TreeRingSlice]
    let centerLabel: String
    var size: CGFloat = 230

    var body: some View {
        TreeRingChart(
            slices: displaySlices,
            centerLabel: displayCenterLabel
        )
        .frame(width: size, height: size)
    }

    private var displaySlices: [TreeRingSlice] {
        if !slices.isEmpty {
            return slices
        }

        // Empty state still hints at the palette the user will see once
        // categories carry spend — gives the rings a sense of latent color.
        return [
            TreeRingSlice(label: "Placeholder 1", value: 0, color: .indigo),
            TreeRingSlice(label: "Placeholder 2", value: 0, color: .green),
            TreeRingSlice(label: "Placeholder 3", value: 0, color: .orange),
        ]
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

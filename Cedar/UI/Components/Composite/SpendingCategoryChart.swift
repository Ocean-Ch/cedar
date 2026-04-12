import SwiftUI
import Charts

// MARK: - SpendingCategoryChart
// Horizontal bar chart showing spending by category for the current period.
// Reuses [TreeRingSlice] already loaded by the ViewModel — no extra data required.
// X-axis hidden (amounts shown via bar length). Y-axis shows category labels.

struct SpendingCategoryChart: View {
    let slices: [TreeRingSlice]

    var body: some View {
        Chart {
            ForEach(slices) { slice in
                BarMark(
                    x: .value("Amount", slice.value),
                    y: .value("Category", slice.label)
                )
                .foregroundStyle(slice.color)
                .cornerRadius(AppRadius.default)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks { _ in
                AxisValueLabel()
                    .font(.appLabel)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        }
        .chartPlotStyle { plot in
            plot.background(Color.clear)
        }
    }
}

// MARK: - Preview

#Preview("SpendingCategoryChart") {
    let slices: [TreeRingSlice] = [
        TreeRingSlice(label: "Essentials", value: 1800, color: .appPrimary),
        TreeRingSlice(label: "Growth",     value: 600,  color: .appSecondary),
        TreeRingSlice(label: "Leisure",    value: 400,  color: .appTertiary),
    ]
    SpendingCategoryChart(slices: slices)
        .frame(height: 180)
        .padding(AppSpacing.xl)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

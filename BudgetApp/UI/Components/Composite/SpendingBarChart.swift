import SwiftUI
import Charts

// MARK: - SpendingDataPoint

struct SpendingDataPoint: Identifiable {
    let id = UUID()
    let date: Date
    let amount: Double
    let isProjected: Bool

    var monthLabel: String {
        date.formatted(.dateTime.month(.abbreviated))
    }
}

// MARK: - SpendingBarChart
// Two bar series: Current Period (primary) and Projected (surfaceContainerHigh).
// No Y-axis labels. Minimal X-axis: month abbreviations only. No grid lines.
// Subtle tree-ring radial texture sits behind the chart area.

struct SpendingBarChart: View {
    let dataPoints: [SpendingDataPoint]

    var body: some View {
        ZStack {
            // Tree-ring radial texture background
            treeRingBackground

            Chart {
                ForEach(dataPoints) { point in
                    BarMark(
                        x: .value("Month", point.monthLabel),
                        y: .value("Amount", point.amount)
                    )
                    .foregroundStyle(
                        point.isProjected
                            ? Color.appSurfaceContainerHigh
                            : Color.appPrimary
                    )
                    .cornerRadius(AppRadius.default)
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic) { _ in
                    AxisValueLabel()
                        .font(.appLabel)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
            .chartYAxis(.hidden)
            .chartPlotStyle { plot in
                plot.background(Color.clear)
            }
        }
    }

    private var treeRingBackground: some View {
        GeometryReader { geo in
            let size = max(geo.size.width, geo.size.height)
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
}

// MARK: - Preview

#Preview("SpendingBarChart") {
    let calendar = Calendar.current
    let now = Date()

    let data: [SpendingDataPoint] = (-6...0).map { offset in
        let date = calendar.date(byAdding: .month, value: offset, to: now)!
        return SpendingDataPoint(
            date: date,
            amount: Double.random(in: 2000...6000),
            isProjected: offset == 0
        )
    }

    SpendingBarChart(dataPoints: data)
        .frame(height: 200)
        .padding(AppSpacing.xl)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

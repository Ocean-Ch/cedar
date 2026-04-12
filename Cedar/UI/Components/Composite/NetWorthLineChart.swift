import SwiftUI
import Charts

// MARK: - NetWorthDataPoint

struct NetWorthDataPoint: Identifiable {
    let id = UUID()
    let date: Date
    let amount: Double
}

// MARK: - NetWorthLineChart
// Line chart showing net worth over time using Swift Charts.
// X-axis: month abbreviations only. Y-axis hidden.
// Smooth catmullRom curve with a subtle gradient area fill.

struct NetWorthLineChart: View {
    let dataPoints: [NetWorthDataPoint]

    var body: some View {
        Chart {
            ForEach(dataPoints) { point in
                LineMark(
                    x: .value("Month", point.date, unit: .month),
                    y: .value("Net Worth", point.amount)
                )
                .foregroundStyle(Color.appPrimary)
                .interpolationMethod(.catmullRom)

                AreaMark(
                    x: .value("Month", point.date, unit: .month),
                    y: .value("Net Worth", point.amount)
                )
                .foregroundStyle(LinearGradient(
                    colors: [Color.appPrimary.opacity(0.1), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .interpolationMethod(.catmullRom)
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated))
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

// MARK: - Preview

#Preview("NetWorthLineChart") {
    let calendar = Calendar.current
    let now = Date()
    let amounts: [Double] = [120_000, 125_000, 122_000, 131_000, 138_000, 142_000]
    let data: [NetWorthDataPoint] = (-5...0).map { offset in
        NetWorthDataPoint(
            date: calendar.date(byAdding: .month, value: offset, to: now)!,
            amount: amounts[offset + 5]
        )
    }
    NetWorthLineChart(dataPoints: data)
        .frame(height: 180)
        .padding(AppSpacing.xl)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

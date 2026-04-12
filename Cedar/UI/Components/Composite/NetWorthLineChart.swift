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
                // Monotone prevents spline overshoot dips between points.
                .interpolationMethod(.monotone)

                AreaMark(
                    x: .value("Month", point.date, unit: .month),
                    y: .value("Net Worth", point.amount)
                )
                .foregroundStyle(LinearGradient(
                    colors: [Color.appPrimary.opacity(0.1), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: yScaleDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated))
                    .font(.appLabel)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Color.appOutlineVariant.opacity(0.18))
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(
                            amount.formatted(
                                .currency(code: "USD").precision(.fractionLength(0))
                            )
                        )
                    }
                }
                .font(.appLabel)
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))
            }
        }
        .chartPlotStyle { plot in
            plot.background(Color.clear)
        }
    }

    private var yScaleDomain: ClosedRange<Double> {
        guard !dataPoints.isEmpty else { return -1...1 }

        let values = dataPoints.map(\.amount)
        let minValue = values.min() ?? 0
        let maxValue = values.max() ?? 0

        if minValue == maxValue {
            let padding = max(abs(minValue) * 0.1, 1)
            return (minValue - padding)...(maxValue + padding)
        }

        let span = maxValue - minValue
        let padding = span * 0.12
        return (minValue - padding)...(maxValue + padding)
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

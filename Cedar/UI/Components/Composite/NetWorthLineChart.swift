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
    let range: NetWorthRange
    let xDomain: ClosedRange<Date>

    var body: some View {
        let yDomain = yScaleDomain
        Chart {
            ForEach(dataPoints) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Net Worth", point.amount)
                )
                .foregroundStyle(Color.appPrimary)
                // Monotone prevents spline overshoot dips between points.
                .interpolationMethod(.monotone)

                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Baseline", yDomain.lowerBound),
                    yEnd: .value("Net Worth", point.amount)
                )
                .foregroundStyle(LinearGradient(
                    colors: [Color.appPrimary.opacity(0.1), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: range.xAxisStrideComponent)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(range.xAxisLabel(for: date))
                    }
                }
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
                .clipped()
        }
    }

    private var yScaleDomain: ClosedRange<Double> {
        guard !dataPoints.isEmpty else { return 0...1 }

        let values = dataPoints.map(\.amount)
        let minValue = values.min() ?? 0
        let maxValue = values.max() ?? 0

        // Net worth should anchor at 0 for positive-only ranges.
        if minValue >= 0 {
            let topPadding = max(maxValue * 0.08, 1)
            return 0...(maxValue + topPadding)
        }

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
    NetWorthLineChart(
        dataPoints: data,
        range: .oneYear,
        xDomain: (calendar.date(byAdding: .year, value: -1, to: now) ?? now)...now
    )
        .frame(height: 180)
        .padding(AppSpacing.xl)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

private extension NetWorthRange {
    var xAxisStrideComponent: Calendar.Component {
        switch self {
        case .oneMonth:
            return .weekOfYear
        case .threeMonths, .oneYear:
            return .month
        case .fiveYears, .allTime:
            return .year
        }
    }

    func xAxisLabel(for date: Date) -> String {
        switch self {
        case .oneMonth:
            return date.formatted(.dateTime.month(.abbreviated).day())
        case .threeMonths, .oneYear:
            return date.formatted(.dateTime.month(.abbreviated))
        case .fiveYears, .allTime:
            return date.formatted(.dateTime.year())
        }
    }
}

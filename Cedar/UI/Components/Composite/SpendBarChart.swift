import SwiftUI
import Charts

// MARK: - MonthlySpendPoint

struct MonthlySpendPoint: Identifiable {
    let id = UUID()
    let monthStart: Date
    let amount: Double
    /// The current (in-progress) month — emphasized as the rightmost bar.
    let isCurrent: Bool
}

// MARK: - SpendBarChart
// One bar per calendar month (default 6-month lookback), height = total spend
// that month, current month emphasized as the rightmost bar.
//
// A bar chart — not a cumulative within-month line like Net Worth — because
// spend is a periodic total that resets each month, so a month-over-month bar
// directly supports the "am I trending up or down" question the delta pill
// raises. A cumulative line would instead answer "how am I pacing this month,"
// which isn't what's being asked here.
//
// Y-axis hidden: the chart's job is shape, not raw values — the headline
// carries the number. The all-zero / pre-history state is handled by the caller
// (`SpendPanel`), so this view always has something to draw.

struct SpendBarChart: View {
    let points: [MonthlySpendPoint]

    var body: some View {
        Chart(points) { point in
            BarMark(
                x: .value("Month", point.monthStart, unit: .month),
                y: .value("Spend", point.amount),
                width: .ratio(0.55)
            )
            .foregroundStyle(point.isCurrent ? Color.appPrimary : Color.appPrimaryFixedDim)
            .cornerRadius(AppRadius.lg)
        }
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...yMax)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month, count: 1)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date.formatted(.dateTime.month(.abbreviated)))
                            .font(.appLabel)
                            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.9))
                    }
                }
            }
        }
    }

    /// Headroom above the tallest bar so it never hugs the top of the plot.
    /// Falls back to a nominal domain when every month is zero so the plot keeps
    /// its footprint instead of collapsing.
    private var yMax: Double {
        let peak = points.map(\.amount).max() ?? 0
        return peak > 0 ? peak * 1.15 : 1
    }
}

// MARK: - Preview support

extension MonthlySpendPoint {
    /// Six months of sample spend, current month last. Setup lives here so the
    /// `#Preview` body can stay a single expression (this codebase's idiom).
    static func previewSeries(_ amounts: [Double] = [2_980, 3_420, 2_610, 3_910, 3_180, 1_740]) -> [MonthlySpendPoint] {
        let cal = Calendar.current
        let now = Date()
        return amounts.enumerated().map { offset, amount in
            MonthlySpendPoint(
                monthStart: cal.date(byAdding: .month, value: offset - (amounts.count - 1), to: now) ?? now,
                amount: amount,
                isCurrent: offset == amounts.count - 1
            )
        }
    }
}

// MARK: - Preview

#Preview("SpendBarChart") {
    SpendBarChart(points: MonthlySpendPoint.previewSeries())
        .frame(width: 620, height: 140)
        .padding(AppSpacing.xl)
        .background(Color.appSurfaceContainerLowest)
}

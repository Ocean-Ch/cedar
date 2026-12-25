import SwiftUI
import Charts

// MARK: - NetWorthDataPoint

struct NetWorthDataPoint: Identifiable {
    let id = UUID()
    let date: Date
    let amount: Double
}

// MARK: - NetWorthLineChart
// Wealthsimple-inspired premium chart for the Dashboard "Net Worth" card.
//
// Design choices:
// • Linear interpolation — sharper, more honest about discrete events.
// • Y-axis hidden — the chart's job is to show *shape*, not raw values.
//   The current total lives in the dashboard hero; hover surfaces specifics.
// • Y-domain padded tightly around min/max instead of anchored to zero, so
//   a flat 40k line doesn't hug the top of the card and read as empty.
// • Crosshair on hover (macOS pointer) or a sideways finger drag (iOS):
//   vertical line + filled dot at the nearest day, and the hovered point is
//   published via `onHover` so the header can swap its caption for a live
//   amount + date readout.

struct NetWorthLineChart: View {
    let dataPoints: [NetWorthDataPoint]
    let xDomain: ClosedRange<Date>
    var onHover: ((NetWorthDataPoint?) -> Void)? = nil

    @State private var hoveredPoint: NetWorthDataPoint? = nil

    var body: some View {
        let yDomain = yScaleDomain
        let axis = AxisPlan.make(for: xDomain)

        Chart {
            ForEach(dataPoints) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Net Worth", point.amount)
                )
                .foregroundStyle(Color.appPrimary)
                .interpolationMethod(.linear)
                .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))

                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Baseline", yDomain.lowerBound),
                    yEnd: .value("Net Worth", point.amount)
                )
                .foregroundStyle(LinearGradient(
                    colors: [Color.appPrimary.opacity(0.12), Color.appPrimary.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                .interpolationMethod(.linear)
            }

            // Terminal marker at the latest data point — subtle anchor for the eye.
            if let last = dataPoints.last {
                PointMark(
                    x: .value("Date", last.date),
                    y: .value("Net Worth", last.amount)
                )
                .symbolSize(36)
                .foregroundStyle(Color.appPrimary)
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: axis.strideComponent, count: axis.strideCount)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self), hasRoomForLabel(at: date) {
                        Text(axis.label(for: date))
                            .font(.appLabel)
                            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.9))
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        #if os(iOS)
        // Axis marks sit at fixed positions; larger type only overlaps.
        .dynamicTypeSize(...DynamicTypeSize.large)
        #endif
        .chartPlotStyle { plot in
            plot.background(Color.clear)
                .clipped()
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                hoverLayer(proxy: proxy, geo: geo)
            }
        }
    }

    /// A mark near the trailing edge has its label cut mid-word ("D" for
    /// "Dec 26"); better no label than a letter of one.
    private func hasRoomForLabel(at date: Date) -> Bool {
        let span = xDomain.upperBound.timeIntervalSince(xDomain.lowerBound)
        guard span > 0 else { return true }
        return xDomain.upperBound.timeIntervalSince(date) / span > 0.08
    }

    // MARK: - Hover layer
    // Transparent capture surface for pointer position + crosshair drawing.

    @ViewBuilder
    private func hoverLayer(proxy: ChartProxy, geo: GeometryProxy) -> some View {
        if let plotAnchor = proxy.plotFrame {
            let plot = geo[plotAnchor]

            ZStack(alignment: .topLeading) {
                let capture = Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            updateHover(atX: location.x, plot: plot, proxy: proxy, clampToPlot: false)
                        case .ended:
                            clearHover()
                        }
                    }

                #if os(iOS)
                // Touch: a sideways drag scrubs; lifting the finger clears,
                // like the Stocks chart. Vertical swipes still scroll the page.
                capture
                    .gesture(HorizontalScrubGesture(
                        onChanged: { location in
                            updateHover(atX: location.x, plot: plot, proxy: proxy, clampToPlot: true)
                        },
                        onEnded: clearHover
                    ))
                    // Tick per day crossed; none when the finger lifts.
                    .sensoryFeedback(.selection, trigger: hoveredPoint?.date) { _, new in new != nil }
                #else
                capture
                #endif

                if let point = hoveredPoint,
                   let xRel = proxy.position(forX: point.date),
                   let yRel = proxy.position(forY: point.amount) {
                    let xAbs = plot.minX + xRel
                    let yAbs = plot.minY + yRel

                    // Crosshair shapes must not intercept hover — when the
                    // pointer enters the dot, the capture rect below fires
                    // `.ended`, clears the hover, the dot vanishes, the
                    // pointer is back over the capture, the dot reappears.
                    // That feedback loop is the visible flicker.
                    ZStack {
                        // Vertical crosshair line spanning the plot height.
                        Rectangle()
                            .fill(Color.appPrimary.opacity(0.35))
                            .frame(width: 1, height: plot.height)
                            .position(x: xAbs, y: plot.midY)

                        // Filled inner dot ringed by surface color so it reads
                        // on top of the line.
                        Circle()
                            .fill(Color.appSurfaceContainerLowest)
                            .frame(width: 12, height: 12)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.appPrimary, lineWidth: 2)
                            )
                            .position(x: xAbs, y: yAbs)
                    }
                    .allowsHitTesting(false)
                }
            }
        }
    }

    /// Moves the crosshair to the day nearest `x` (in the overlay's space).
    /// A pointer leaving the plot clears the hover; a finger dragged past
    /// either end pins to that end instead, so scrubbing never drops out.
    private func updateHover(atX x: CGFloat, plot: CGRect, proxy: ChartProxy, clampToPlot: Bool) {
        var xInPlot = x - plot.minX
        if clampToPlot {
            xInPlot = min(max(xInPlot, 0), plot.width)
        } else if xInPlot < 0 || xInPlot > plot.width {
            clearHover()
            return
        }
        guard let date: Date = proxy.value(atX: xInPlot),
              let nearest = nearestPoint(to: date),
              nearest.id != hoveredPoint?.id
        else { return }
        hoveredPoint = nearest
        onHover?(nearest)
    }

    private func clearHover() {
        guard hoveredPoint != nil else { return }
        hoveredPoint = nil
        onHover?(nil)
    }

    private func nearestPoint(to date: Date) -> NetWorthDataPoint? {
        guard !dataPoints.isEmpty else { return nil }
        return dataPoints.min(by: { lhs, rhs in
            abs(lhs.date.timeIntervalSince(date)) < abs(rhs.date.timeIntervalSince(date))
        })
    }

    // MARK: - Y scale
    // Tight padding around min/max — never anchor at zero. The chart's job
    // is to show shape; absolute totals live in the dashboard hero.

    private var yScaleDomain: ClosedRange<Double> {
        guard !dataPoints.isEmpty else { return 0...1 }

        let values = dataPoints.map(\.amount)
        let minValue = values.min() ?? 0
        let maxValue = values.max() ?? 0

        if minValue == maxValue {
            let pad = max(abs(minValue) * 0.05, 1)
            return (minValue - pad)...(maxValue + pad)
        }

        let span = maxValue - minValue
        let pad = span * 0.12
        return (minValue - pad)...(maxValue + pad)
    }
}

// MARK: - AxisPlan
// Picks a stride + label format that matches the *actual* span of the chart's
// x-domain. Keeps tick density between roughly 4 and 8 marks across the width.

private struct AxisPlan {
    let strideComponent: Calendar.Component
    let strideCount: Int
    private let format: Date.FormatStyle

    func label(for date: Date) -> String {
        date.formatted(format)
    }

    static func make(for domain: ClosedRange<Date>) -> AxisPlan {
        let days = Calendar.current
            .dateComponents([.day], from: domain.lowerBound, to: domain.upperBound)
            .day ?? 0

        let crossesYear = !Calendar.current.isDate(
            domain.lowerBound, equalTo: domain.upperBound, toGranularity: .year
        )

        switch days {
        case ..<8:
            return AxisPlan(
                strideComponent: .day,
                strideCount: 1,
                format: .dateTime.month(.abbreviated).day()
            )
        case ..<22:
            return AxisPlan(
                strideComponent: .day,
                strideCount: 3,
                format: .dateTime.month(.abbreviated).day()
            )
        case ..<46:
            return AxisPlan(
                strideComponent: .weekOfYear,
                strideCount: 1,
                format: .dateTime.month(.abbreviated).day()
            )
        case ..<120:
            return AxisPlan(
                strideComponent: .weekOfYear,
                strideCount: 2,
                format: .dateTime.month(.abbreviated).day()
            )
        case ..<400:
            return AxisPlan(
                strideComponent: .month,
                strideCount: 1,
                format: crossesYear
                    ? .dateTime.month(.abbreviated).year(.twoDigits)
                    : .dateTime.month(.abbreviated)
            )
        case ..<1100:
            return AxisPlan(
                strideComponent: .month,
                strideCount: 3,
                format: .dateTime.month(.abbreviated).year(.twoDigits)
            )
        default:
            return AxisPlan(
                strideComponent: .year,
                strideCount: 1,
                format: .dateTime.year()
            )
        }
    }
}

// MARK: - Preview

#Preview("NetWorthLineChart — 10 day window") {
    let calendar = Calendar.current
    let now = Date()
    let amounts: [Double] = [
        36_500, 36_780, 37_120, 37_900, 38_240,
        38_410, 39_050, 39_320, 39_700, 40_000,
    ]
    let data: [NetWorthDataPoint] = amounts.enumerated().map { offset, amount in
        NetWorthDataPoint(
            date: calendar.date(byAdding: .day, value: offset - (amounts.count - 1), to: now)!,
            amount: amount
        )
    }
    NetWorthLineChart(
        dataPoints: data,
        xDomain: (data.first?.date ?? now)...now
    )
    .frame(height: 240)
    .padding(AppSpacing.xl)
    .background(Color.appSurfaceContainerLowest)
    .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

#Preview("NetWorthLineChart — 1 year window") {
    let calendar = Calendar.current
    let now = Date()
    let amounts: [Double] = [
        120_000, 125_000, 122_000, 131_000, 138_000,
        142_000, 148_000, 151_000, 158_000, 162_000,
        167_000, 172_000,
    ]
    let data: [NetWorthDataPoint] = (0..<amounts.count).map { i in
        NetWorthDataPoint(
            date: calendar.date(byAdding: .month, value: i - amounts.count + 1, to: now)!,
            amount: amounts[i]
        )
    }
    NetWorthLineChart(
        dataPoints: data,
        xDomain: (data.first?.date ?? now)...now
    )
    .frame(height: 240)
    .padding(AppSpacing.xl)
    .background(Color.appSurfaceContainerLowest)
    .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

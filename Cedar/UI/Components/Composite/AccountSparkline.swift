import SwiftUI
import Charts

// MARK: - AccountSparkline
// Tiny per-account balance line. No axes, no labels — the silhouette is the
// whole point. Shares the Net Worth chart's stroke + gradient so the visual
// vocabulary stays consistent between Dashboard and per-account cards.
//
// `points` is oldest -> newest. Values are plotted as-is (signed): a credit
// account whose balance drops more negative will show a descending line,
// which is the most honest read of the underlying data.

struct AccountSparkline: View {
    let points: [Double]

    var body: some View {
        if points.count >= 2, let domain = yDomain() {
            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { index, value in
                    LineMark(
                        x: .value("t", index),
                        y: .value("balance", value)
                    )
                    .foregroundStyle(Color.appPrimary)
                    .interpolationMethod(.linear)
                    .lineStyle(StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))

                    AreaMark(
                        x: .value("t", index),
                        yStart: .value("base", domain.lowerBound),
                        yEnd: .value("balance", value)
                    )
                    .foregroundStyle(LinearGradient(
                        colors: [Color.appPrimary.opacity(0.14), Color.appPrimary.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .interpolationMethod(.linear)
                }
            }
            .chartYScale(domain: domain)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartPlotStyle { plot in plot.background(Color.clear) }
        } else {
            // Single point — render a faint baseline so the slot doesn't
            // collapse and cause the card to jitter while data loads.
            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.25))
                .frame(height: 1)
                .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    /// Tight padding around min/max so a near-flat series doesn't hug the
    /// top of the frame. Mirrors NetWorthLineChart's approach.
    private func yDomain() -> ClosedRange<Double>? {
        guard let lo = points.min(), let hi = points.max() else { return nil }
        if lo == hi {
            let pad = max(abs(lo) * 0.05, 1)
            return (lo - pad)...(hi + pad)
        }
        let pad = (hi - lo) * 0.18
        return (lo - pad)...(hi + pad)
    }
}

// MARK: - Preview

#Preview("AccountSparkline") {
    VStack(spacing: AppSpacing.lg) {
        AccountSparkline(points: [40_000, 39_500, 40_200, 41_000, 40_800, 42_100, 42_500])
            .frame(height: 44)
            .padding(AppSpacing.md)
            .background(Color.appSurfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))

        AccountSparkline(points: [-12_000, -13_200, -14_500, -15_100, -16_800, -16_900])
            .frame(height: 44)
            .padding(AppSpacing.md)
            .background(Color.appSurfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

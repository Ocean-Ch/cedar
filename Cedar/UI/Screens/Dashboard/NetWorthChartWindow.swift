import Foundation

// MARK: - NetWorthChartWindow
// The net-worth chart's view of the ledger for one `ChartRange`: the points
// to draw, the x-domain to draw them in, the endpoint-to-endpoint delta, and
// the "Since …" caption shown when the requested range reaches back before
// the data does. Computed once per range so the macOS dashboard card and the
// iPhone hero share one definition of "what does 1M mean".

struct NetWorthChartWindow {
    /// Points fed to the chart. When the ledger has fewer than two snapshots
    /// in range, falls back to a flat line at the current net worth so a
    /// dashboard with a balance but no usable history still reads as
    /// truthful instead of contradicting the hero with a $0 line.
    let points: [NetWorthDataPoint]
    /// X-domain for the chart, clamped to actual data at both ends.
    let domain: ClosedRange<Date>
    /// Endpoint-to-endpoint % change across the window. Nil when there's
    /// nothing to compare against — single-point ranges or a zero baseline.
    let delta: (label: String, isPositive: Bool)?
    /// "Since Mar 3, 2026" when the requested range would extend before the
    /// user's data — reassures them the timeline is honest, not broken.
    let trackingSinceCaption: String?
    /// True when real history (≥ 2 points) is being drawn.
    let hasData: Bool
}

extension DashboardViewModel {

    func chartWindow(for range: ChartRange) -> NetWorthChartWindow {
        let now = Date()
        let sorted = netWorthHistory.sorted { $0.date < $1.date }

        // Domain clamped to data — we never invent zero days before the
        // ledger actually began.
        let clampedDomain: ClosedRange<Date>
        if let dataStart = sorted.first?.date {
            let rangeFloor = range.lowerBoundDate(from: now) ?? dataStart
            let lower = max(rangeFloor, dataStart)
            let upper = max(sorted.last?.date ?? now, lower)
            clampedDomain = lower <= upper ? lower...upper : upper...upper
        } else {
            clampedDomain = now...now
        }

        let filtered = sorted.filter { clampedDomain.contains($0.date) }
        let hasData = filtered.count >= 2

        let domain: ClosedRange<Date>
        let points: [NetWorthDataPoint]
        if hasData {
            domain = clampedDomain
            points = filtered
        } else {
            // No usable history: span the selected range (or the last month
            // for all-time, which has no intrinsic anchor without data) and
            // draw a flat baseline at today's net worth.
            let lower = range.lowerBoundDate(from: now)
                ?? Calendar.current.date(byAdding: .month, value: -1, to: now)
                ?? now
            domain = lower <= now ? lower...now : now...now
            let amount = NSDecimalNumber(decimal: netWorth).doubleValue
            points = [
                NetWorthDataPoint(date: domain.lowerBound, amount: amount),
                NetWorthDataPoint(date: domain.upperBound, amount: amount),
            ]
        }

        var delta: (label: String, isPositive: Bool)? = nil
        if let first = filtered.first, let last = filtered.last, filtered.count >= 2,
           abs(first.amount) > 0.005 {
            let pct = (last.amount - first.amount) / abs(first.amount) * 100
            let sign = pct >= 0 ? "+" : ""
            delta = ("\(sign)\(String(format: "%.1f", pct))%", pct >= 0)
        }

        var caption: String? = nil
        if let dataStart = dataStartDate,
           let rangeFloor = range.lowerBoundDate(from: now),
           rangeFloor < dataStart {
            caption = "Since \(dataStart.formatted(.dateTime.month(.abbreviated).day().year()))"
        }

        return NetWorthChartWindow(
            points: points,
            domain: domain,
            delta: delta,
            trackingSinceCaption: caption,
            hasData: hasData
        )
    }
}

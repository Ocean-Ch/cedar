import Foundation

// MARK: - AccountPeriodStats
// Per-account stats scoped to a chart-range window: balance sparkline,
// inflow/outflow, net internal transfers, and endpoint-to-endpoint percent
// change. Consumed by the Accounts screen cards and the account detail
// header, both of which recompute these as a unit when the range changes.

struct AccountPeriodStats {
    var sparkline: [Double]
    var inflow: Decimal
    var outflow: Decimal
    /// Signed net of internal transfers in the window (money moved between the
    /// user's own accounts). Shown as its own figure so IN/OUT keep meaning
    /// real spending/income while the balance still reconciles. Defaults to 0
    /// so preview fixtures need not supply it.
    var transfersNet: Decimal = 0
    /// Endpoint-to-endpoint % change across the window — nil when the start
    /// balance is zero (no meaningful denominator).
    var percentChange: Double?
}

// MARK: - AccountPeriodStatsCalculator
// Pure windowed-stats math for a single account, shared by the Accounts
// screen cards and the account detail header so an account never tells two
// stories about the same window. Stateless; flow decomposition delegates to
// AccountFlowsCalculator (also shared with the debug API).

enum AccountPeriodStatsCalculator {

    /// Soft cap on sparkline samples so a 5-year window doesn't render 1,800
    /// micro-points. Card sparklines are ~150pt wide; ~60 samples keep the
    /// silhouette smooth without over-detailing.
    static let maxSparklineSamples = 60

    /// Build the sparkline + inflow/outflow + percent change for a single
    /// account inside `[windowStart, referenceDate]`. Sparkline samples are
    /// taken at evenly spaced cutoffs; balance at each cutoff is the live
    /// balance minus transactions that landed after that cutoff.
    ///
    /// - Parameters:
    ///   - liveBalance: the account's current posted balance (its own currency).
    ///   - transactions: every transaction for this one account (any order).
    static func make(
        liveBalance: Decimal,
        transactions: [Transaction],
        windowStart: Date,
        referenceDate: Date
    ) -> AccountPeriodStats {
        // Inflow / outflow over the window (posted only), the balance the
        // account already held at the window start, and the net internal
        // transfers. Transfers are always broken out on the consuming surface
        // (hence `includeTransfersInFlows: false` regardless of the household
        // setting) so IN/OUT read as real spending/income.
        let flows = AccountFlowsCalculator.flows(
            liveBalance: liveBalance,
            transactions: transactions,
            windowStart: windowStart,
            referenceDate: referenceDate,
            includeTransfersInFlows: false
        )

        // Percent change endpoint-to-endpoint. Guard against zero-denominator
        // edge cases (brand-new account, exactly-zero opening balance).
        let percentChange: Double?
        if flows.startBalance == 0 {
            percentChange = nil
        } else {
            let startD = NSDecimalNumber(decimal: flows.startBalance).doubleValue
            let liveD = NSDecimalNumber(decimal: liveBalance).doubleValue
            let pct = (liveD - startD) / abs(startD) * 100
            percentChange = pct.isFinite ? pct : nil
        }

        let sparkline = makeSparkline(
            liveBalance: liveBalance,
            transactions: transactions,
            from: windowStart,
            to: referenceDate
        )

        return AccountPeriodStats(
            sparkline: sparkline,
            inflow: flows.inflow,
            outflow: flows.outflow,
            transfersNet: flows.transfersNet,
            percentChange: percentChange
        )
    }

    /// Evenly sample `[start, end]` and compute the balance at each sample by
    /// reversing the ledger: live − sum(transactions after the sample point).
    /// Capped at `maxSparklineSamples` so 5-year windows stay smooth without
    /// over-rendering.
    private static func makeSparkline(
        liveBalance: Decimal,
        transactions: [Transaction],
        from start: Date,
        to end: Date
    ) -> [Double] {
        let totalSeconds = end.timeIntervalSince(start)
        guard totalSeconds > 0 else { return [NSDecimalNumber(decimal: liveBalance).doubleValue] }

        // Posted only, so the reversal lands on the same posted balance the
        // headline shows (pending would make the latest sample disagree with it).
        let posted = transactions.posted
        let sampleCount = min(maxSparklineSamples, max(2, Int(totalSeconds / 86_400) + 1))
        let step = totalSeconds / Double(sampleCount - 1)

        return (0..<sampleCount).map { i in
            let t = start.addingTimeInterval(step * Double(i))
            // Transactions strictly after this sample point are the ones we
            // must subtract from the live balance to get the balance as of t.
            let afterT = posted
                .filter { $0.date > t }
                .reduce(Decimal.zero) { $0 + $1.amount }
            return NSDecimalNumber(decimal: liveBalance - afterT).doubleValue
        }
    }
}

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
    /// Gross internal transfers in the window (money moved between the user's
    /// own accounts), split by direction as positive magnitudes. Shown as
    /// their own figures so IN/OUT keep meaning real spending/income while
    /// the balance still reconciles. Gross, not netted: a window holding an
    /// $8k inbound and a $5k outbound must not read as a single "$3k in".
    /// Default 0 so preview fixtures need not supply them.
    var transfersIn: Decimal = 0
    var transfersOut: Decimal = 0
    var transfersNet: Decimal { transfersIn - transfersOut }
    /// Endpoint-to-endpoint % change across the window — nil when the start
    /// balance is zero (no meaningful denominator).
    var percentChange: Double?
}

// MARK: - Chip values
// The per-type folding rule behind the flow chips on account cards and the
// account detail header. Lives next to the stats so both surfaces derive
// chips from one place and never tell two stories.

struct AccountFlowChipValues: Equatable {
    /// The "in" / "paid" chip. For credit accounts this includes inbound
    /// transfer legs: a card is paid *by* moving money from another of the
    /// user's accounts, so excluding transfers would pin PAID at $0 forever.
    let inflow: Decimal
    /// The "out" / "charged" chip.
    let outflow: Decimal
    /// Gross inbound internal transfers still shown as their own ⇄ chip.
    /// Zero for credit accounts (folded into `inflow` above).
    let transfersIn: Decimal
    /// Gross outbound internal transfers (⇄ chip): draws and cash advances
    /// on credit, ordinary moves elsewhere.
    let transfersOut: Decimal
}

extension AccountPeriodStats {
    func chipValues(for type: AccountType) -> AccountFlowChipValues {
        if type == .credit {
            return AccountFlowChipValues(
                inflow: inflow + transfersIn, outflow: outflow,
                transfersIn: 0, transfersOut: transfersOut)
        }
        return AccountFlowChipValues(
            inflow: inflow, outflow: outflow,
            transfersIn: transfersIn, transfersOut: transfersOut)
    }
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
    ///   - valueSnapshots: this account's market values, when it is
    ///     market-valued (see `AccountBalanceCalculator`). Its balance over
    ///     time then comes from them, not from rewinding the ledger — a
    ///     brokerage's ledger only holds the deposits Cedar recorded, and
    ///     rewinding those would draw every deposit as a price move.
    static func make(
        liveBalance: Decimal,
        transactions: [Transaction],
        windowStart: Date,
        referenceDate: Date,
        valueSnapshots: [AccountValueSnapshot] = []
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
        let balanceAt: (Date) -> Decimal = valueSnapshots.isEmpty
            ? { t in ledgerBalance(liveBalance: liveBalance, posted: transactions.posted, at: t) }
            : { t in marketValue(valueSnapshots, posted: transactions.posted, at: t) }
        let startBalance = valueSnapshots.isEmpty ? flows.startBalance : balanceAt(windowStart)

        let percentChange: Double?
        if startBalance == 0 {
            percentChange = nil
        } else {
            let startD = NSDecimalNumber(decimal: startBalance).doubleValue
            let liveD = NSDecimalNumber(decimal: liveBalance).doubleValue
            let pct = (liveD - startD) / abs(startD) * 100
            percentChange = pct.isFinite ? pct : nil
        }

        let sparkline = makeSparkline(
            liveBalance: liveBalance,
            balanceAt: balanceAt,
            from: windowStart,
            to: referenceDate
        )

        return AccountPeriodStats(
            sparkline: sparkline,
            inflow: flows.inflow,
            outflow: flows.outflow,
            transfersIn: flows.transfersIn,
            transfersOut: flows.transfersOut,
            percentChange: percentChange
        )
    }

    /// Evenly sample `[start, end]` and compute the balance at each sample by
    /// reversing the ledger: live − sum(transactions after the sample point).
    /// Capped at `maxSparklineSamples` so 5-year windows stay smooth without
    /// over-rendering.
    private static func makeSparkline(
        liveBalance: Decimal,
        balanceAt: (Date) -> Decimal,
        from start: Date,
        to end: Date
    ) -> [Double] {
        let totalSeconds = end.timeIntervalSince(start)
        guard totalSeconds > 0 else { return [NSDecimalNumber(decimal: liveBalance).doubleValue] }

        let sampleCount = min(maxSparklineSamples, max(2, Int(totalSeconds / 86_400) + 1))
        let step = totalSeconds / Double(sampleCount - 1)

        return (0..<sampleCount).map { i in
            let t = start.addingTimeInterval(step * Double(i))
            return NSDecimalNumber(decimal: balanceAt(t)).doubleValue
        }
    }

    /// A ledger account's balance as of `t`: live − the posted rows strictly
    /// after it. Posted only, so the latest sample lands on the same posted
    /// balance the headline shows.
    private static func ledgerBalance(liveBalance: Decimal, posted: [Transaction], at t: Date) -> Decimal {
        liveBalance - posted.filter { $0.date > t }.reduce(Decimal.zero) { $0 + $1.amount }
    }

    /// A market-valued account's value as of `t`: the latest snapshot on or
    /// before it. Before the first snapshot nothing was recorded, so — as in
    /// `NetWorthHistoryCalculator` — the first value is carried back less the
    /// deposits made between `t` and that first day.
    private static func marketValue(
        _ snapshots: [AccountValueSnapshot], posted: [Transaction], at t: Date
    ) -> Decimal {
        let sorted = snapshots.sorted { $0.date < $1.date }
        if let latest = sorted.last(where: { $0.date <= t }) {
            return latest.value
        }
        guard let first = sorted.first else { return 0 }
        let firstDayEnd = Calendar.current.date(
            byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: first.date)) ?? first.date
        let between = posted
            .filter { $0.date > t && $0.date < firstDayEnd }
            .reduce(Decimal.zero) { $0 + $1.amount }
        return first.value - between
    }
}

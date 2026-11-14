import Foundation

// MARK: - NetWorthHistoryPoint
// One point on the net-worth line: the total on a given day. `amount` is chart
// geometry — kept in Double to match the dashboard hero's Double formatting, so
// the curve and the headline can never disagree by a rounding step.

struct NetWorthHistoryPoint: Equatable {
    let date: Date
    let amount: Double
}

// MARK: - NetWorthHistoryCalculator
// Pure net-worth-over-time math, extracted from DashboardViewModel so the
// dashboard chart and the read-only debug API share one implementation.
// Stateless, no repository dependencies; lives in Helpers/ so neither caller
// reaches through the other (and no use case calls another).
//
// Builds a truthful daily series by walking transactions forward from the
// pre-transaction account balance. Only the account portion of net worth moves
// with the ledger; assets and liabilities have no per-day history, so their net
// contribution (`nonAccountNetWorth`) is held constant across every point
// rather than leaking into the transaction rewind.
//
// Market-valued accounts (any account with `AccountValueSnapshot`s — a
// brokerage linked through Plaid Investments) don't rewind through the ledger:
// their balance is the market's, not the sum of their transactions. Each day
// they contribute their most recent snapshot on or before that day. Before
// their first snapshot nothing was recorded, so the first value is carried
// back, adjusted by any transactions the account has from that period — which
// is how a manually entered deposit ("moved $2,000 in on Oct 3") puts the
// money in the right place on the curve instead of counting it twice.
//
// History begins at the earliest of any account's `createdAt` or the first
// transaction date — never before, so a 10-day-old ledger can't render phantom
// $0 years. Each amount is converted into `displayCurrency` by its own
// account's currency, so the rewound series matches the converted net-worth
// headline (which sums account balances in the display currency).

enum NetWorthHistoryCalculator {

    /// - Parameters:
    ///   - netWorth: The canonical current net worth (display currency). The
    ///     series is rewound from this anchor and the final point is snapped
    ///     back to it, so the curve always ends exactly on the headline.
    ///   - nonAccountNetWorth: assets − liabilities, held constant across every
    ///     point (these carry no per-day history).
    ///   - valueSnapshots: daily market values; the accounts they name are
    ///     treated as market-valued (see the type comment).
    static func build(
        accounts: [Account],
        transactions: [Transaction],
        netWorth: Decimal,
        nonAccountNetWorth: Decimal,
        valueSnapshots: [AccountValueSnapshot] = [],
        converter: CurrencyConverter = .shared,
        displayCurrency: String = AppPreferences.displayCurrencyCode,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> [NetWorthHistoryPoint] {
        // Pending rows are excluded so the curve rewinds from the same posted
        // balance the net-worth headline uses (see `Sequence.posted`); a pending
        // charge must not carve a dip the balance doesn't reflect.
        let sortedTransactions = transactions.posted.sorted { $0.date < $1.date }

        let earliestAccount = accounts.map(\.createdAt).min()
        let earliestTransaction = sortedTransactions.first?.date
        let candidates = [earliestAccount, earliestTransaction].compactMap { $0 }
        guard let earliestRaw = candidates.min() else { return [] }

        let startDay = calendar.startOfDay(for: earliestRaw)
        let endDay = calendar.startOfDay(for: now)

        // Convert each amount into the display currency by its own account's
        // currency, so a CAD ledger entry moves the (USD-denominated) line by the
        // right amount.
        let currencyByAccount = Dictionary(
            accounts.map { ($0.id, $0.currency) },
            uniquingKeysWith: { first, _ in first }
        )
        func toDisplay(_ amount: Decimal, account: UUID) -> Double {
            let value = converter.convert(amount, from: currencyByAccount[account] ?? displayCurrency, to: displayCurrency)
            return NSDecimalNumber(decimal: value).doubleValue
        }

        // Market-valued accounts: their snapshots, and the transactions dated
        // up to the end of their first snapshot's day (the only ones that can
        // shape the carried-back value).
        let knownAccounts = Set(accounts.map(\.id))
        var markets: [MarketSeries] = Dictionary(
            grouping: valueSnapshots.filter { knownAccounts.contains($0.accountId) },
            by: \.accountId
        ).map { accountId, snapshots in
            let points = snapshots
                .map { (day: calendar.startOfDay(for: $0.date), value: toDisplay($0.value, account: accountId)) }
                .sorted { $0.day < $1.day }
            let firstDayEnd = calendar.date(byAdding: .day, value: 1, to: points[0].day) ?? points[0].day
            let early = sortedTransactions
                .filter { $0.accountId == accountId && $0.date < firstDayEnd }
                .map { (date: $0.date, amount: toDisplay($0.amount, account: accountId)) }
            return MarketSeries(
                points: points,
                earlyTransactions: early,
                earlyRemaining: early.reduce(0) { $0 + $1.amount }
            )
        }
        let marketIds = Set(valueSnapshots.map(\.accountId)).intersection(knownAccounts)
        let ledgerTransactions = sortedTransactions.filter { !marketIds.contains($0.accountId) }

        let offset = NSDecimalNumber(decimal: nonAccountNetWorth).doubleValue
        let currentWorth = NSDecimalNumber(decimal: netWorth).doubleValue
        let marketNow = markets.reduce(0) { $0 + ($1.points.last?.value ?? 0) }
        let ledgerNow = currentWorth - offset - marketNow
        let totalChange = ledgerTransactions.reduce(0.0) { $0 + toDisplay($1.amount, account: $1.accountId) }
        var runningLedger = ledgerNow - totalChange

        var points: [NetWorthHistoryPoint] = []
        var txIndex = 0
        var day = startDay
        while day <= endDay {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            while txIndex < ledgerTransactions.count, ledgerTransactions[txIndex].date < nextDay {
                runningLedger += toDisplay(ledgerTransactions[txIndex].amount, account: ledgerTransactions[txIndex].accountId)
                txIndex += 1
            }
            var marketTotal = 0.0
            for i in markets.indices {
                marketTotal += markets[i].value(through: nextDay)
            }
            points.append(NetWorthHistoryPoint(date: day, amount: runningLedger + marketTotal + offset))
            if nextDay == day { break }
            day = nextDay
        }

        // Snap the final point to the canonical current net worth — protects
        // against floating-point drift across many transactions.
        if let last = points.last, last.date == endDay {
            points[points.count - 1] = NetWorthHistoryPoint(date: last.date, amount: currentWorth)
        }

        return points
    }

    /// One market-valued account's walk through the days. Advanced in
    /// ascending day order only, so each lookup is amortized O(1).
    private struct MarketSeries {
        /// Snapshot values by local day, ascending, already in display currency.
        let points: [(day: Date, value: Double)]
        /// The account's transactions up to the end of its first snapshot's day.
        let earlyTransactions: [(date: Date, amount: Double)]
        /// Sum of the early transactions not yet reached by the walk — what
        /// still has to happen between "now in the walk" and the first snapshot.
        var earlyRemaining: Double
        var pointIndex = 0
        var earlyIndex = 0

        /// The account's value at the end of the day that ends at `dayEnd`.
        mutating func value(through dayEnd: Date) -> Double {
            while earlyIndex < earlyTransactions.count, earlyTransactions[earlyIndex].date < dayEnd {
                earlyRemaining -= earlyTransactions[earlyIndex].amount
                earlyIndex += 1
            }
            while pointIndex < points.count, points[pointIndex].day < dayEnd {
                pointIndex += 1
            }
            if pointIndex > 0 { return points[pointIndex - 1].value }
            // Before the first snapshot: its value, less what the account's
            // own transactions added between this day and that one.
            return points[0].value - earlyRemaining
        }
    }
}

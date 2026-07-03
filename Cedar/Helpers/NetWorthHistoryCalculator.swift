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
// History begins at the earliest of any account's `createdAt` or the first
// transaction date — never before, so a 10-day-old ledger can't render phantom
// $0 years. Each transaction is converted into `displayCurrency` by its own
// account's currency, so the rewound series matches the converted net-worth
// headline (which sums account balances in the display currency).

enum NetWorthHistoryCalculator {

    /// - Parameters:
    ///   - netWorth: The canonical current net worth (display currency). The
    ///     series is rewound from this anchor and the final point is snapped
    ///     back to it, so the curve always ends exactly on the headline.
    ///   - nonAccountNetWorth: assets − liabilities, held constant across every
    ///     point (these carry no per-day history).
    static func build(
        accounts: [Account],
        transactions: [Transaction],
        netWorth: Decimal,
        nonAccountNetWorth: Decimal,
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

        // Convert each transaction into the display currency by its own account's
        // currency, so a CAD ledger entry moves the (USD-denominated) line by the
        // right amount.
        let currencyByAccount = Dictionary(
            accounts.map { ($0.id, $0.currency) },
            uniquingKeysWith: { first, _ in first }
        )
        func convertedAmount(_ tx: Transaction) -> Double {
            let value = converter.convert(tx.amount, from: currencyByAccount[tx.accountId] ?? displayCurrency, to: displayCurrency)
            return NSDecimalNumber(decimal: value).doubleValue
        }

        let offset = NSDecimalNumber(decimal: nonAccountNetWorth).doubleValue
        let currentWorth = NSDecimalNumber(decimal: netWorth).doubleValue
        let accountsNow = currentWorth - offset
        let totalChange = sortedTransactions.reduce(0.0) { $0 + convertedAmount($1) }
        var runningAccounts = accountsNow - totalChange

        var points: [NetWorthHistoryPoint] = []
        var txIndex = 0
        var day = startDay
        while day <= endDay {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            while txIndex < sortedTransactions.count, sortedTransactions[txIndex].date < nextDay {
                runningAccounts += convertedAmount(sortedTransactions[txIndex])
                txIndex += 1
            }
            points.append(NetWorthHistoryPoint(date: day, amount: runningAccounts + offset))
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
}

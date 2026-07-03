import Foundation

/// A monetary total that remembers its per-currency composition, so a caller
/// can render it either folded into one display-currency figure (`convert`
/// mode) or broken out inline per currency (`perCurrency` mode) — see
/// `CurrencyAggregationMode` and `MoneyFormat`.
///
/// Amounts are kept in their own currency's units and only converted on demand
/// via the shared `CurrencyConverter`, so no precision is lost until display.
struct MoneyBreakdown: Equatable {

    /// currency code → amount in that currency's own units.
    private(set) var byCurrency: [String: Decimal]

    init() { byCurrency = [:] }

    init(_ amount: Decimal, _ currency: String) {
        byCurrency = [currency.uppercased(): amount]
    }

    mutating func add(_ amount: Decimal, _ currency: String) {
        byCurrency[currency.uppercased(), default: 0] += amount
    }

    mutating func add(_ other: MoneyBreakdown) {
        for (code, amount) in other.byCurrency { add(amount, code) }
    }

    /// True when every currency nets to zero (or there are none) — used to pick
    /// an empty-state figure rather than an empty string.
    var isEmpty: Bool {
        byCurrency.values.allSatisfy { $0 == 0 }
    }

    /// The whole total folded into `display` using the shared converter. A
    /// missing rate falls back to identity (see `CurrencyConverter.convert`).
    func total(
        in display: String = AppPreferences.displayCurrencyCode,
        using converter: CurrencyConverter = .shared
    ) -> Decimal {
        byCurrency.reduce(Decimal.zero) { sum, entry in
            sum + converter.convert(entry.value, from: entry.key, to: display)
        }
    }

    /// Currencies carrying a non-zero amount, ordered display-currency-first
    /// then alphabetically, so the inline breakdown reads stably (the user's
    /// own currency leads).
    func currencies(display: String = AppPreferences.displayCurrencyCode) -> [String] {
        let present = byCurrency.filter { $0.value != 0 }.keys.map { $0 }
        let display = display.uppercased()
        return present.sorted { lhs, rhs in
            if lhs == display { return true }
            if rhs == display { return false }
            return lhs < rhs
        }
    }

    /// Amount held in a specific currency (0 if absent).
    func amount(in currency: String) -> Decimal {
        byCurrency[currency.uppercased()] ?? 0
    }

    // MARK: - Builders

    /// Accumulate transactions into a breakdown, keyed by each transaction's
    /// account currency. `amount` selects what to add per row (signed net,
    /// abs of expenses, etc.); return `nil` to skip a row. Unmapped accounts
    /// fall back to `display`.
    static func from(
        _ transactions: [Transaction],
        currencyByAccount: [UUID: String],
        display: String = AppPreferences.displayCurrencyCode,
        amount: (Transaction) -> Decimal?
    ) -> MoneyBreakdown {
        var breakdown = MoneyBreakdown()
        for tx in transactions {
            guard let value = amount(tx) else { continue }
            breakdown.add(value, currencyByAccount[tx.accountId] ?? display)
        }
        return breakdown
    }
}

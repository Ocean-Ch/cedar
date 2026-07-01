import Foundation

/// Converts monetary amounts between currencies using a cached snapshot of
/// exchange rates. All rates are quoted against a single pivot currency, so a
/// cross-rate A→B is `amount × rate[B] / rate[A]`.
///
/// The active snapshot is process-wide (`shared`) so synchronous aggregate use
/// cases can convert without threading a repository through every call — the
/// same idiom as `AppPreferences.displayCurrencyCode`. It is rebuilt from the
/// cached `exchange_rate` table at launch and after each successful refresh.
struct CurrencyConverter {

    /// The currency all stored rates are quoted against. `rates[q]` is the
    /// number of units of `q` per 1 `pivot`.
    static let pivot = "USD"

    /// pivot → quote multipliers. Always contains `pivot` itself at 1.
    private let rates: [String: Decimal]

    init(rates: [String: Decimal]) {
        var normalized = rates
        normalized[Self.pivot] = 1
        self.rates = normalized
    }

    /// Process-wide active snapshot. Empty until the first rebuild — an empty
    /// snapshot converts only same-currency amounts (everything else returns
    /// the input unchanged), so the app degrades gracefully before rates load.
    nonisolated(unsafe) static var shared = CurrencyConverter(rates: [:])

    /// Rebuild the shared snapshot from cached rows. Only rows quoted against
    /// `pivot` participate; anything else is ignored.
    static func rebuildShared(from cached: [ExchangeRate]) {
        var dict: [String: Decimal] = [:]
        for row in cached where row.base.uppercased() == pivot {
            dict[row.quote.uppercased()] = row.rate
        }
        shared = CurrencyConverter(rates: dict)
    }

    /// Whether `from → to` can be converted with the current snapshot. Callers
    /// that must distinguish "no rate available" from a genuine 1:1 use this;
    /// `convert` alone falls back to the input on a miss.
    func canConvert(from: String, to: String) -> Bool {
        let f = from.uppercased(), t = to.uppercased()
        return f == t || (rates[f] != nil && rates[t] != nil)
    }

    /// Convert `amount` from one ISO 4217 currency to another. Returns the
    /// amount unchanged when the pair isn't in the snapshot, so aggregates never
    /// crash or drop values just because a rate is temporarily unavailable.
    func convert(_ amount: Decimal, from: String, to: String) -> Decimal {
        let f = from.uppercased(), t = to.uppercased()
        if f == t { return amount }
        guard let rateFrom = rates[f], let rateTo = rates[t], rateFrom > 0 else {
            return amount
        }
        return amount * rateTo / rateFrom
    }

    /// Convenience: convert into the user's current display currency.
    func toDisplayCurrency(_ amount: Decimal, from: String) -> Decimal {
        convert(amount, from: from, to: AppPreferences.displayCurrencyCode)
    }
}

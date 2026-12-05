import Foundation

/// The single place aggregate money strings are produced, so every rollup
/// (net worth, inflow/outflow, total spend) honours the user's
/// `CurrencyAggregationMode` identically.
///
/// Per-item figures that are always shown in one native currency (an account
/// card, a transaction row) don't go through here — they format directly.
enum MoneyFormat {

    /// A `Double`-typed figure (a few legacy view summaries still carry one)
    /// as money, rounded to the cent — for anywhere figures get added exactly.
    static func decimal(_ value: Double) -> Decimal {
        var exact = Decimal(value)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &exact, 2, .plain)
        return rounded
    }

    /// A currency amount split into sign, symbol/code prefix, and bare
    /// numeral, so a view can style them differently (smaller, muted prefix
    /// next to a full-size numeral) instead of rendering one opaque string.
    /// The sign is its own segment — rendered at prefix scale it reads as a
    /// stray dash, so views draw it at numeral scale ("−US$799", big minus).
    struct MoneyParts: Equatable, Identifiable {
        let currency: String
        /// "−" (typographic minus, U+2212) for negative amounts, else empty.
        var sign: String = ""
        let prefix: String
        let numeral: String
        var id: String { currency }
    }

    /// Locale every formatted amount here goes through. The device's own
    /// region locale suppresses the prefix for whichever currency is "home"
    /// (e.g. en_US renders USD as bare `$` but CAD as `CA$`), which reads as
    /// asymmetric once two currencies sit side by side. `en_001` ("English,
    /// World") has no home currency, so it disambiguates every currency the
    /// same way (`US$`, `CA$`, `MX$`, …) regardless of the device's region.
    /// Only affects the prefix/symbol — number grouping elsewhere in the app
    /// still follows the device locale.
    private static let locale = Locale(identifier: "en_001")

    /// The bare symbol/code Foundation would prefix `currency` with under
    /// `locale` — the same data `single(_:currency:)` draws its prefix from.
    private static func symbol(for currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = currency
        return formatter.currencySymbol ?? currency
    }

    /// Format one amount in a specific currency. `fractionDigits` defaults to
    /// `nil`, which lets Foundation pick the currency's standard minor-unit
    /// precision (2 for USD/CAD, 0 for JPY, …); pass an explicit value for
    /// Cedar's whole-dollar aggregate style.
    static func single(
        _ amount: Decimal,
        currency: String,
        fractionDigits: Int? = nil
    ) -> String {
        if let fractionDigits {
            return amount.formatted(.currency(code: currency).locale(locale).precision(.fractionLength(fractionDigits)))
        }
        return amount.formatted(.currency(code: currency).locale(locale))
    }

    /// Same amount as `single(_:currency:fractionDigits:)`, split into
    /// (sign, prefix, numeral) parts. Foundation's leading hyphen becomes a
    /// standalone typographic minus so it renders before the prefix at
    /// numeral scale ("−US$799") — kept on the numeral it read "US$-799",
    /// and folded into the prefix it shrank to a stray dash.
    static func singleParts(
        _ amount: Decimal,
        currency: String,
        fractionDigits: Int? = nil
    ) -> MoneyParts {
        let composed = single(amount, currency: currency, fractionDigits: fractionDigits)
        let symbol = symbol(for: currency)
        var numeral = composed
            .replacingOccurrences(of: symbol, with: "")
            .trimmingCharacters(in: .whitespaces)
        var sign = ""
        if numeral.hasPrefix("-") {
            numeral.removeFirst()
            sign = "−"
        }
        return MoneyParts(currency: currency, sign: sign, prefix: symbol, numeral: numeral)
    }

    /// Format a per-currency breakdown honouring the aggregation mode:
    ///   • `.convert`     → one figure in the display currency.
    ///   • `.perCurrency` → each currency inline, e.g. `CA$12,340 · US$8,900`.
    /// Falls back to a zero figure in the display currency when empty, so a
    /// card never renders a blank value.
    static func aggregate(
        _ breakdown: MoneyBreakdown,
        fractionDigits: Int = 0,
        display: String = AppPreferences.displayCurrencyCode,
        mode: CurrencyAggregationMode = AppPreferences.currencyAggregation
    ) -> String {
        aggregateParts(breakdown, fractionDigits: fractionDigits, display: display, mode: mode)
            .map { $0.sign + $0.prefix + $0.numeral }
            .joined(separator: " · ")
    }

    /// Same breakdown as `aggregate(_:fractionDigits:display:mode:)`, as one
    /// `MoneyParts` per segment — one element in `.convert` mode, one per
    /// currency in `.perCurrency` mode.
    static func aggregateParts(
        _ breakdown: MoneyBreakdown,
        fractionDigits: Int = 0,
        display: String = AppPreferences.displayCurrencyCode,
        mode: CurrencyAggregationMode = AppPreferences.currencyAggregation
    ) -> [MoneyParts] {
        switch mode {
        case .convert:
            return [singleParts(breakdown.total(in: display), currency: display, fractionDigits: fractionDigits)]
        case .perCurrency:
            let codes = breakdown.currencies(display: display)
            guard !codes.isEmpty else {
                return [singleParts(0, currency: display, fractionDigits: fractionDigits)]
            }
            return codes.map { singleParts(breakdown.amount(in: $0), currency: $0, fractionDigits: fractionDigits) }
        }
    }
}

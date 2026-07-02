import Foundation

/// The single place aggregate money strings are produced, so every rollup
/// (net worth, inflow/outflow, total spend) honours the user's
/// `CurrencyAggregationMode` identically.
///
/// Per-item figures that are always shown in one native currency (an account
/// card, a transaction row) don't go through here — they format directly.
enum MoneyFormat {

    /// Format one amount in a specific currency. `fractionDigits` defaults to 0
    /// to match Cedar's aggregate style (whole-dollar rollups).
    static func single(
        _ amount: Decimal,
        currency: String,
        fractionDigits: Int = 0
    ) -> String {
        amount.formatted(.currency(code: currency).precision(.fractionLength(fractionDigits)))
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
        switch mode {
        case .convert:
            return single(breakdown.total(in: display), currency: display, fractionDigits: fractionDigits)
        case .perCurrency:
            let codes = breakdown.currencies(display: display)
            guard !codes.isEmpty else {
                return single(0, currency: display, fractionDigits: fractionDigits)
            }
            return codes
                .map { single(breakdown.amount(in: $0), currency: $0, fractionDigits: fractionDigits) }
                .joined(separator: " · ")
        }
    }
}

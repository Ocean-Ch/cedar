import Foundation

/// A cached foreign-exchange rate: one unit of `base` equals `rate` units of
/// `quote`. Cedar stores everything against a single pivot base (see
/// `CurrencyConverter.pivot`) and derives cross-rates from that, so the local
/// cache stays small and conversions work offline from the last refresh.
struct ExchangeRate: Equatable {
    var base: String
    var quote: String
    var rate: Decimal
    var asOf: Date
}

import Foundation

/// How Cedar renders an aggregate that spans more than one currency.
///
/// • `convert` — fold every currency into the display currency and show a
///   single figure (e.g. `$21,240`). The default; needs live/cached FX rates.
/// • `perCurrency` — show each currency on its own, joined inline, so nothing
///   is hidden behind a conversion (e.g. `CA$12,340 · US$8,900`).
///
/// Only affects *aggregate rollups* (net worth, inflow/outflow, total spend).
/// Per-item figures (an account card, a single transaction) always render in
/// their own native currency regardless of this setting.
enum CurrencyAggregationMode: String, Codable, CaseIterable {
    case convert
    case perCurrency

    var label: String {
        switch self {
        case .convert:     return "Convert"
        case .perCurrency: return "Per-currency"
        }
    }
}

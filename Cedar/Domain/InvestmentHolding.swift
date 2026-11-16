import Foundation

/// One position in an investment account as of the most recent sync — e.g.
/// 12.5 shares of VTI. Replaced wholesale on every sync, so the table always
/// mirrors what the brokerage reports right now; history lives in
/// `AccountValueSnapshot`, not here.
struct InvestmentHolding: Equatable, Identifiable {
    let id: UUID
    var accountId: UUID
    /// Plaid's identifier for the security, stable across syncs.
    var securityId: String
    var ticker: String?
    var name: String
    /// Plaid's security type: equity, etf, mutual fund, cash, fixed income…
    var securityType: String?
    var quantity: Decimal
    /// The brokerage's last price per unit.
    var price: Decimal
    /// The brokerage's valuation of the whole position.
    var value: Decimal
    /// Total paid for the position, when the brokerage reports it.
    var costBasis: Decimal?
    var currency: String
    /// When the brokerage's price was current, falling back to the sync time.
    var asOf: Date
}

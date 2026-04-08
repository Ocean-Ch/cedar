import Foundation

/// Converts monetary amounts between currencies given an exchange rate.
/// Rate source is external — the caller is responsible for providing a valid rate.
enum CurrencyConverter {

    /// Converts an amount from one currency to another using the provided rate.
    /// - Parameters:
    ///   - amount: The amount in the source currency.
    ///   - rate: The exchange rate (1 unit of source = `rate` units of target).
    /// - Returns: The converted amount.
    static func convert(amount: Decimal, rate: Decimal) -> Decimal {
        amount * rate
    }
}

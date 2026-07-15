import Foundation

/// Resolves an entered amount + optional foreign currency into what a
/// transaction actually stores: `amount` in the account's own currency, plus
/// the entered figure as original-denomination provenance when a conversion
/// happened. Shared by the create and update transaction use cases (no use
/// case calls another — hence Helpers/).
enum CurrencyDenomination {

    struct Resolved: Equatable {
        /// In the account's currency, rounded to cents when converted.
        let amount: Decimal
        /// The entered figure and its ISO code — nil unless a conversion
        /// actually happened.
        let originalAmount: Decimal?
        let originalCurrency: String?
    }

    /// Converts at the current cached exchange-rate snapshot. Throws when
    /// the pair has no rate: silently storing an unconverted figure would
    /// corrupt the account's balance, which is worse than asking the user
    /// to retry after rates refresh.
    static func resolve(
        amount: Decimal,
        currency: String?,
        account: Account,
        converter: CurrencyConverter = .shared
    ) throws -> Resolved {
        let accountCode = account.currency.uppercased()
        guard let entered = currency?.uppercased(), entered != accountCode else {
            return Resolved(amount: amount, originalAmount: nil, originalCurrency: nil)
        }
        guard converter.canConvert(from: entered, to: accountCode) else {
            throw AppError.validationFailed(
                "No exchange rate available for \(entered) → \(accountCode); try again after rates refresh (Settings → Refresh Rates)")
        }
        var converted = converter.convert(amount, from: entered, to: accountCode)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &converted, 2, .plain)
        guard rounded != 0 else {
            throw AppError.validationFailed("Amount converts to zero in \(accountCode)")
        }
        return Resolved(amount: rounded, originalAmount: amount, originalCurrency: entered)
    }
}

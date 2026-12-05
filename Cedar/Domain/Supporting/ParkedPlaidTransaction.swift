import Foundation

/// A Plaid transaction for an account that had no Cedar mapping when it
/// arrived. Plaid's cursor has already moved past it, so it is kept here and
/// imported once the account is mapped, instead of being lost.
struct ParkedPlaidTransaction: Equatable {
    var plaidTransactionId: String
    var plaidAccountId: String
    /// The transaction as Plaid sent it, JSON-encoded.
    var payload: Data
    var parkedAt: Date
}

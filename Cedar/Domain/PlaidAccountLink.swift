import Foundation

/// Maps a single Plaid `account_id` to a Cedar `account.id`. Created during
/// the post-Link account mapping flow and consulted on every sync to route
/// imported transactions to the right Cedar account.
struct PlaidAccountLink: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var plaidAccountId: String
    var plaidConnectionId: UUID
    var cedarAccountId: UUID
    var plaidAccountName: String
    var plaidAccountType: String
    var plaidAccountSubtype: String
    /// Bank-reported balance at the most recent sync, already signed into
    /// Cedar's ledger convention (negative = debt). Compared against the
    /// computed live balance it exposes drift — transactions the bank knows
    /// about that Cedar never received. `nil` until the first snapshot.
    var lastKnownBalance: Decimal? = nil
    var lastBalanceSyncAt: Date? = nil
}

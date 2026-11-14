import Foundation

/// One day's market value for an account whose balance follows the market
/// rather than its ledger — today, investment accounts linked through Plaid
/// Investments.
///
/// A brokerage account's value moves every trading day with no transaction
/// behind it, so `openingBalance + sum(transactions)` can't describe it. For
/// any account that has snapshots, the latest snapshot *is* the live balance
/// (see `AccountBalanceCalculator`), and the series of snapshots is its
/// net-worth history (see `NetWorthHistoryCalculator`).
///
/// One row per account per local day: a later sync on the same day overwrites
/// that day's value, so the series stays daily however often Cedar syncs.
struct AccountValueSnapshot: Equatable {
    var accountId: UUID
    /// Local midnight of the day this value belongs to.
    var date: Date
    /// Signed in Cedar's ledger convention (positive = asset), in the
    /// account's own currency.
    var value: Decimal
    /// When the value was last written — the time of the sync that produced it.
    var recordedAt: Date
}

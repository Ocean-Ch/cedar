import Foundation

/// The Plaid product a *new* Item is created with. Chosen once, at Link time,
/// and it decides what the Item is billed for and which endpoints Cedar may
/// call on it afterwards.
///
/// - `transactions`: banks and cards. The ledger comes from `/transactions/sync`.
/// - `investments`: brokerages. Holdings and market value come from
///   `/investments/holdings/get`. Plaid's Transactions product doesn't cover
///   investment accounts, so a brokerage linked for `transactions` alone shows
///   no accounts at all.
///
/// Both are per-Item monthly subscriptions, not per-call fees, so syncing more
/// often costs nothing extra. What *does* cost is touching another product's
/// endpoint on an Item: calling `/transactions/sync` on an investments-only
/// Item initializes Transactions on it and starts a second subscription. The
/// sync engine therefore reads each Item's product list from Plaid before
/// calling anything product-specific (see `PlaidSyncEngine.sync`).
enum PlaidProduct: String, CaseIterable {
    case transactions
    case investments
}

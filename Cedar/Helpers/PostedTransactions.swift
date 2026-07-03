import Foundation

extension Sequence where Element == Transaction {
    /// Posted transactions only — pending rows are dropped.
    ///
    /// Cedar pins each account's live balance to the bank's *posted* balance
    /// (Plaid `balances.current`, applied in `reconcileNewAccountBalance`).
    /// Pending charges are still stored and shown in transaction lists for
    /// visibility, but they must never move a balance or net worth: if they
    /// did, the balance would drift from the bank's the moment a pending charge
    /// posts (the row flips to posted with the same amount, so the total can't
    /// change) and only a manual reconcile would realign it.
    ///
    /// Every balance / net-worth sum therefore folds its input through
    /// `.posted`. This is the single definition of that rule — grep `.posted`
    /// to find every site that honours it.
    var posted: [Transaction] { filter { !$0.isPending } }
}

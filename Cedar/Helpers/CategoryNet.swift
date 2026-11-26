import Foundation

// MARK: - CategoryNet
// How much one transaction adds to its category's total — the single rule
// behind every category figure (spending report, category cards, dashboard,
// budgets), so a category card, its budget and the drill-in list that opens
// from it always add up to the same number.
//
// Totals are *net*: a refund or a friend paying you back, filed under the
// category it offsets, takes money back off that category instead of being
// ignored. A $423.90 dinner with $352.66 sent back by friends is $71.24 of
// Dining Out, not $423.90. Matched transfers never count. Stateless; lives in
// Helpers/ so use cases share it without calling one another.

enum CategoryNet {

    /// The amount `txn` adds to a `kind` category's total, in its account's
    /// currency: positive for what the category is about (money out for an
    /// expense category, money in for an income one), negative for what
    /// offsets it (a refund; an income reversal). Nil for a matched transfer.
    static func contribution(of txn: Transaction, kind: CategoryKind) -> Decimal? {
        guard txn.transferPairId == nil else { return nil }
        switch kind {
        case .expense: return -txn.amount
        case .income:  return txn.amount
        }
    }

    /// A category total never reads below zero: a month where the refunds
    /// outweigh the spending shows nothing spent, not negative spending.
    static func floored(_ total: Decimal) -> Decimal {
        max(total, 0)
    }
}

import Foundation

// MARK: - NetFlows
// The money-in / money-out pair for a set of transactions (the IN and OUT
// cards on the Transactions screen), netted by the same rule as every
// category figure (`CategoryNet`).
//
// A payback filed under the expense category it offsets lowers OUT instead
// of adding to IN: $423.90 of dinners with $352.66 sent back by friends is
// $71.24 out, not $423.90 out and $352.66 in. In the same way, a reversal
// filed under an income category lowers IN. Without this, every
// reimbursement shows up twice, once as income and again as the spending it
// repaid. Uncategorized rows have nothing to net against, so they count by
// their sign.
//
// Like a category card, a category never adds a negative amount: when its
// offsets outweigh its own rows, the excess moves to the opposite card. So
// IN − OUT still equals the plain sum of the amounts it covers, and the
// cards' difference never changes because of netting.
//
// Matched transfers are skipped unless `includeTransfers` is on (the
// "include transfers in flows" setting). When on, they count by their sign,
// as they always have. Amounts are kept per currency so they convert at
// display time.

enum NetFlows {

    struct Totals: Equatable {
        var inflow = MoneyBreakdown()
        var outflow = MoneyBreakdown()
    }

    static func totals(
        _ transactions: [Transaction],
        kindByCategory: [UUID: CategoryKind],
        currencyByAccount: [UUID: String],
        includeTransfers: Bool,
        display: String = AppPreferences.displayCurrencyCode
    ) -> Totals {
        struct Bucket: Hashable { let categoryId: UUID; let currency: String }

        var totals = Totals()
        var netByBucket: [Bucket: (kind: CategoryKind, net: Decimal)] = [:]

        func addBySign(_ amount: Decimal, _ currency: String) {
            if amount > 0 { totals.inflow.add(amount, currency) }
            if amount < 0 { totals.outflow.add(-amount, currency) }
        }

        for txn in transactions {
            let currency = currencyByAccount[txn.accountId] ?? display
            if txn.transferPairId != nil {
                if includeTransfers { addBySign(txn.amount, currency) }
                continue
            }
            guard let categoryId = txn.categoryId,
                  let kind = kindByCategory[categoryId],
                  let contribution = CategoryNet.contribution(of: txn, kind: kind) else {
                addBySign(txn.amount, currency)
                continue
            }
            let bucket = Bucket(categoryId: categoryId, currency: currency)
            netByBucket[bucket, default: (kind, 0)].net += contribution
        }

        for (bucket, entry) in netByBucket {
            let positive = CategoryNet.floored(entry.net)
            let excess = positive - entry.net   // > 0 only when offsets won
            switch entry.kind {
            case .expense:
                if positive != 0 { totals.outflow.add(positive, bucket.currency) }
                if excess != 0 { totals.inflow.add(excess, bucket.currency) }
            case .income:
                if positive != 0 { totals.inflow.add(positive, bucket.currency) }
                if excess != 0 { totals.outflow.add(excess, bucket.currency) }
            }
        }
        return totals
    }
}

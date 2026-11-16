import Foundation

// MARK: - AccountBalanceCalculator
// The one definition of an account's live balance, shared by
// GetAccountBalanceUseCase and GetNetWorthUseCase so the Accounts screen and
// the net-worth headline can never disagree.
//
// Two kinds of account:
//   • Ledger accounts (chequing, savings, cards, manual investment accounts):
//     `openingBalance + sum(posted transactions)`. Pending rows are excluded so
//     the balance tracks the bank's posted balance (see `Sequence.posted`).
//   • Market-valued accounts — any account with at least one
//     `AccountValueSnapshot`, i.e. a brokerage linked through Plaid
//     Investments: the latest snapshot's value. Their worth moves with prices,
//     which no transaction records, so the ledger formula would freeze them at
//     whatever they held on the day they were linked.

enum AccountBalanceCalculator {

    /// Live balance per account id, in each account's own currency.
    static func balances(
        accounts: [Account],
        transactions: [Transaction],
        valueSnapshots: [AccountValueSnapshot]
    ) -> [UUID: Decimal] {
        let marketValues = latestValues(valueSnapshots)
        let txByAccount = Dictionary(grouping: transactions, by: \.accountId)
        return Dictionary(uniqueKeysWithValues: accounts.map { account in
            if let marketValue = marketValues[account.id] {
                return (account.id, marketValue)
            }
            let sum = (txByAccount[account.id] ?? []).posted.reduce(Decimal.zero) { $0 + $1.amount }
            return (account.id, account.openingBalance + sum)
        })
    }

    /// The most recent snapshot's value per account. Accounts absent from the
    /// result have no snapshots and are ledger accounts.
    static func latestValues(_ snapshots: [AccountValueSnapshot]) -> [UUID: Decimal] {
        var latest: [UUID: AccountValueSnapshot] = [:]
        for snapshot in snapshots {
            if let current = latest[snapshot.accountId], current.date >= snapshot.date { continue }
            latest[snapshot.accountId] = snapshot
        }
        return latest.mapValues(\.value)
    }
}

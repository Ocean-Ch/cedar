import Foundation

/// Surfaces cross-sync duplicate Plaid imports for the Settings "clean up"
/// action, resolving each removable row's account name + currency for display.
struct FindDuplicateImportsUseCase {

    /// A single row eligible for removal (an older duplicate copy).
    struct DuplicateRow: Identifiable {
        let id: UUID          // the transaction id to remove
        let merchant: String
        let date: Date
        let amount: Decimal
        let currency: String
        let accountName: String
    }

    private let transactions: TransactionRepositoryProtocol
    private let accounts: AccountRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol, accounts: AccountRepositoryProtocol) {
        self.transactions = transactions
        self.accounts = accounts
    }

    func execute() throws -> [DuplicateRow] {
        let all = try transactions.fetchAll(filter: TransactionFilter())
        let accountsById = Dictionary(uniqueKeysWithValues: try accounts.fetchAll().map { ($0.id, $0) })
        return DuplicateImportDetector.duplicates(in: all).flatMap { group in
            group.removals.map { txn in
                let account = accountsById[txn.accountId]
                return DuplicateRow(
                    id: txn.id,
                    merchant: txn.merchant,
                    date: txn.date,
                    amount: txn.amount,
                    currency: account?.currency ?? AppPreferences.displayCurrencyCode,
                    accountName: account?.name ?? "—")
            }
        }
    }
}

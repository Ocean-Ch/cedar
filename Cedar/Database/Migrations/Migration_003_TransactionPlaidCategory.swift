import GRDB

/// Adds Plaid's `personal_finance_category` (the `detailed` string, e.g.
/// `LOAN_PAYMENTS_CREDIT_CARD_PAYMENT`) to each transaction. Used by
/// `PlaidSyncEngine` to detect the two legs of an internal transfer and pair
/// them so they drop out of spending reports. Nullable — only Plaid-imported
/// rows carry it; manual transactions leave it `nil`.
enum Migration_003_TransactionPlaidCategory {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("003_TransactionPlaidCategory") { db in
            try db.alter(table: "transaction") { t in
                t.add(column: "plaidCategory", .text)
            }
        }
    }
}

import GRDB

// Account.balance was originally stored as the *live* balance, but Cedar now
// derives live balance from `openingBalance + sum(transactions)`. The stored
// column is conceptually the opening balance, so rename it on disk to match.
enum Migration_004_RenameAccountBalanceColumn {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("004_RenameAccountBalanceColumn") { db in
            try db.execute(sql: "ALTER TABLE account RENAME COLUMN balance TO openingBalance")
        }
    }
}

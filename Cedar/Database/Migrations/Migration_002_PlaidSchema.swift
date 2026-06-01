import GRDB

enum Migration_002_PlaidSchema {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("002_PlaidSchema") { db in
            try db.create(table: "plaid_connection") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("institutionId", .text).notNull()
                t.column("institutionName", .text).notNull()
                t.column("keychainTag", .text).notNull().unique()
                t.column("cursor", .text)
                t.column("lastSyncedAt", .datetime)
                t.column("syncStatus", .text).notNull()
                t.column("lastErrorMessage", .text)
            }

            try db.create(table: "plaid_account_link") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("plaidAccountId", .text).notNull().unique()
                t.column("plaidConnectionId", .text).notNull()
                t.column("cedarAccountId", .text).notNull()
                t.column("plaidAccountName", .text).notNull()
                t.column("plaidAccountType", .text).notNull()
                t.column("plaidAccountSubtype", .text).notNull()
            }

            try db.alter(table: "transaction") { t in
                t.add(column: "plaidTransactionId", .text)
                t.add(column: "importSource", .text)
                t.add(column: "needsReview", .boolean).notNull().defaults(to: false)
            }

            try db.create(
                index: "transaction_plaidTransactionId",
                on: "transaction",
                columns: ["plaidTransactionId"],
                unique: true,
                ifNotExists: true
            )
        }
    }
}

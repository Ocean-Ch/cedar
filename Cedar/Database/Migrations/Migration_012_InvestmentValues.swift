import GRDB

/// Storage for brokerage accounts linked through Plaid Investments.
///
/// - `account_value_snapshot`: one market value per account per local day.
///   An investment account's balance moves with the market, not with
///   transactions, so its live balance and its net-worth history both come
///   from here. Keyed on (accountId, date) so a second sync on the same day
///   overwrites rather than duplicates.
/// - `investment_holding`: the positions behind that value as of the latest
///   sync, replaced wholesale each time.
///
/// Money columns are TEXT holding a `Decimal` string, matching every other
/// money column in the schema. Both tables cascade on account deletion.
enum Migration_012_InvestmentValues {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("012_InvestmentValues") { db in
            try db.create(table: "account_value_snapshot") { t in
                t.column("accountId", .text).notNull()
                    .references("account", onDelete: .cascade)
                t.column("date", .datetime).notNull()
                t.column("value", .text).notNull()
                t.column("recordedAt", .datetime).notNull()
                t.primaryKey(["accountId", "date"])
            }

            try db.create(table: "investment_holding") { t in
                t.column("id", .text).primaryKey()
                t.column("accountId", .text).notNull()
                    .references("account", onDelete: .cascade)
                    .indexed()
                t.column("securityId", .text).notNull()
                t.column("ticker", .text)
                t.column("name", .text).notNull()
                t.column("securityType", .text)
                t.column("quantity", .text).notNull()
                t.column("price", .text).notNull()
                t.column("value", .text).notNull()
                t.column("costBasis", .text)
                t.column("currency", .text).notNull()
                t.column("asOf", .datetime).notNull()
            }
        }
    }
}

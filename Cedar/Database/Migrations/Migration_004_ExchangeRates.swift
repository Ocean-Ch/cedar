import GRDB

/// Local cache of foreign-exchange rates powering multi-currency aggregation.
/// Each row is `rate` units of `quote` per 1 `base`; Cedar fetches everything
/// against a single pivot base (see `CurrencyConverter.pivot`). `(base, quote)`
/// is the primary key so a refresh upserts in place. Decimal is stored as
/// String to preserve precision, matching every other money column.
enum Migration_004_ExchangeRates {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("004_ExchangeRates") { db in
            try db.create(table: "exchange_rate") { t in
                t.column("base", .text).notNull()
                t.column("quote", .text).notNull()
                t.column("rate", .text).notNull()       // Decimal as String
                t.column("asOf", .datetime).notNull()
                t.primaryKey(["base", "quote"])
            }
        }
    }
}

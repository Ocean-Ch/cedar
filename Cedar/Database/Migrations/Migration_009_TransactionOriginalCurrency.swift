import GRDB

/// Adds the original denomination of a transaction entered in a currency
/// other than its account's. `amount` stays authoritative and stays in the
/// account's currency — every balance, flow, and report keeps summing a
/// single unit per account. The pair recorded here is provenance only:
/// what the user actually typed (`originalAmount`) and the ISO code it was
/// denominated in (`originalCurrency`), so the ledger can show "US$993.18"
/// beside the converted figure instead of silently rewriting history.
///
/// Both columns are nil for same-currency rows (the overwhelming default),
/// so no backfill is needed.
enum Migration_009_TransactionOriginalCurrency {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("009_TransactionOriginalCurrency") { db in
            try db.alter(table: "transaction") { t in
                t.add(column: "originalAmount", .text)
                t.add(column: "originalCurrency", .text)
            }
        }
    }
}

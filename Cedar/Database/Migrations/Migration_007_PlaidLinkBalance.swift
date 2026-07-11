import GRDB

/// Adds bank-truth tracking to `plaid_account_link`: the balance Plaid
/// reported at the most recent sync (`lastKnownBalance`, stored signed in
/// Cedar's ledger convention — negative = debt) and when it was captured
/// (`lastBalanceSyncAt`). Comparing it against the computed live balance
/// exposes drift — the only way to detect transactions Plaid never delivered.
/// Both nullable: rows predating this migration have no snapshot yet.
enum Migration_007_PlaidLinkBalance {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("007_PlaidLinkBalance") { db in
            try db.alter(table: "plaid_account_link") { t in
                t.add(column: "lastKnownBalance", .text)
                t.add(column: "lastBalanceSyncAt", .datetime)
            }
        }
    }
}

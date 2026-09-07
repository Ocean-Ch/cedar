import GRDB

/// Adds an `updatedAt` stamp to every table that carries user intent, and the
/// triggers that maintain it.
///
/// This is groundwork for syncing Cedar between the Mac and the iPhone. The
/// bank data itself doesn't need replicating — both devices pull the same
/// transactions from Plaid and converge through the unique index on
/// `plaidTransactionId` — so what actually has to travel is the part the user
/// authored: categorisations, rules, budgets, transfer links, manual rows.
/// Reconciling those needs an answer to "which side edited this last", and
/// `createdAt` cannot give it.
///
/// Maintained by triggers rather than by the repositories, for two reasons:
/// no existing write path has to change (so nothing regresses), and no future
/// one can forget. `INSERT` seeds the stamp from `createdAt`; `UPDATE` moves
/// it to now. The `WHEN NEW.updatedAt IS OLD.updatedAt` guard means a writer
/// that sets the column itself — a sync engine applying a remote change, which
/// must preserve the originating device's timestamp — wins over the trigger,
/// and doubles as recursion protection should `recursive_triggers` ever be on.
///
/// The timestamp format matches how GRDB writes `Date` ("YYYY-MM-DD
/// HH:MM:SS.SSS", UTC), so the column decodes as a `Date` like any other.
///
/// `transaction_tag` is deliberately excluded: it is a pure join table with a
/// composite key and no rows are ever updated, only inserted and deleted, so
/// tag membership syncs as set addition/removal rather than by timestamp.
///
/// No index on `updatedAt` yet — the "changed since" query that would want one
/// arrives with the sync engine, which should pick the index to match its own
/// access pattern.
enum Migration_011_UpdatedAt {

    /// Tables carrying user-authored state, all of them `id` + `createdAt`.
    private static let tables = [
        "account",
        "category",
        "tag",
        "transaction",
        "budget",
        "rule",
        "asset",
        "liability",
    ]

    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("011_UpdatedAt") { db in
            for table in tables {
                // `transaction` is a SQL keyword, so every reference is quoted.
                let quoted = "\"\(table)\""
                let onInsert = "\"\(table)_updatedAt_insert\""
                let onUpdate = "\"\(table)_updatedAt_update\""

                // Nullable by necessity: SQLite's ALTER TABLE ADD COLUMN only
                // accepts a constant default, and there isn't one that means
                // "now". The backfill and the insert trigger below keep it
                // populated in practice.
                try db.execute(sql: "ALTER TABLE \(quoted) ADD COLUMN updatedAt DATETIME")

                // Existing rows: the last known edit is the only one recorded.
                try db.execute(sql: "UPDATE \(quoted) SET updatedAt = createdAt")

                try db.execute(sql: """
                    CREATE TRIGGER \(onInsert)
                    AFTER INSERT ON \(quoted)
                    FOR EACH ROW WHEN NEW.updatedAt IS NULL
                    BEGIN
                        UPDATE \(quoted) SET updatedAt = NEW.createdAt WHERE id = NEW.id;
                    END
                    """)

                try db.execute(sql: """
                    CREATE TRIGGER \(onUpdate)
                    AFTER UPDATE ON \(quoted)
                    FOR EACH ROW WHEN NEW.updatedAt IS OLD.updatedAt
                    BEGIN
                        UPDATE \(quoted)
                        SET updatedAt = strftime('%Y-%m-%d %H:%M:%f', 'now')
                        WHERE id = NEW.id;
                    END
                    """)
            }
        }
    }
}

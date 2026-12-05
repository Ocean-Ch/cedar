import GRDB

/// iCloud sync bookkeeping (docs/sync.md).
///
/// • `sync_control` — one row whose `applying` flag is set while the sync
///   engine writes rows it received, so those writes don't echo back out. A
///   plain table rather than a custom SQL function, so the triggers below
///   still run in the `sqlite3` shell, where hand-run fixes happen.
/// • `sync_outbox` — the set of rows changed locally and not yet in iCloud,
///   one entry per row however often it changed. Filled by triggers, so every
///   writer is covered: use cases, the Plaid sync, the debug API, hand SQL.
/// • `sync_record_meta` — per record, CloudKit's system fields (its change
///   tag) and when the row last changed, for last-writer-wins.
/// • `sync_state` — the engine's serialized state, keyed blobs.
/// • `sync_deferred` — received records that couldn't be applied yet (a newer
///   app's schema, or a row whose account hasn't arrived).
/// • `deleted_transaction` — ids of deleted Plaid-imported rows, so a device
///   whose Plaid feed is behind doesn't import a row the user deleted
///   elsewhere. Cleared when the same id is written again.
/// • `plaid_parked_transaction` — Plaid transactions for accounts with no
///   mapping yet, kept instead of dropped (the cursor moves past them).
///
/// The update triggers fire only when a synced column really changed, so the
/// no-op saves the Plaid sync makes don't flood iCloud. They are built from
/// each table's columns as of this migration: a later migration that adds a
/// synced column must recreate that table's update trigger.
enum Migration_013_CloudSync {

    /// Table → (SQL naming the row, given `NEW` or `OLD`; columns that never sync).
    private static var synced: [(table: String, key: (String) -> String, localColumns: Set<String>)] {
        let byId: (String) -> String = { "\($0).id" }
        return [
            ("account", byId, []),
            ("category", byId, []),
            ("tag", byId, []),
            ("budget", byId, []),
            ("rule", byId, []),
            ("asset", byId, []),
            ("liability", byId, []),
            ("transaction", byId, []),
            ("plaid_connection", byId, ["syncStatus", "lastSyncedAt", "lastErrorMessage"]),
            ("plaid_account_link", byId, ["lastKnownBalance", "lastBalanceSyncAt"]),
            ("account_value_snapshot", { "\($0).accountId || '|' || \($0).date" }, []),
        ]
    }

    private static let notApplying =
        "(SELECT applying FROM sync_control WHERE id = 1) = 0"

    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("013_CloudSync") { db in
            try db.create(table: "sync_control") { t in
                t.column("id", .integer).primaryKey()
                t.column("applying", .integer).notNull().defaults(to: 0)
            }
            try db.execute(sql: "INSERT INTO sync_control (id, applying) VALUES (1, 0)")

            try db.create(table: "sync_outbox") { t in
                t.column("tableName", .text).notNull()
                t.column("recordKey", .text).notNull()
                t.column("changedAt", .datetime).notNull()
                t.primaryKey(["tableName", "recordKey"])
            }
            try db.create(table: "sync_record_meta") { t in
                t.column("recordName", .text).primaryKey()
                t.column("systemFields", .blob)
                t.column("modifiedAt", .datetime)
            }
            try db.create(table: "sync_state") { t in
                t.column("key", .text).primaryKey()
                t.column("value", .blob).notNull()
            }
            try db.create(table: "sync_deferred") { t in
                t.column("recordName", .text).primaryKey()
                t.column("payload", .blob).notNull()
                t.column("reason", .text).notNull()
                t.column("deferredAt", .datetime).notNull()
            }
            try db.create(table: "deleted_transaction") { t in
                t.column("id", .text).primaryKey()
                t.column("deletedAt", .datetime).notNull()
            }
            try db.create(table: "plaid_parked_transaction") { t in
                t.column("plaidTransactionId", .text).primaryKey()
                t.column("plaidAccountId", .text).notNull().indexed()
                t.column("payload", .blob).notNull()
                t.column("parkedAt", .datetime).notNull()
            }

            let now = "strftime('%Y-%m-%d %H:%M:%f', 'now')"
            for spec in synced {
                let quoted = "\"\(spec.table)\""
                let enqueue = { (row: String) in
                    """
                    INSERT OR REPLACE INTO sync_outbox (tableName, recordKey, changedAt)
                    VALUES ('\(spec.table)', \(spec.key(row)), \(now));
                    """
                }
                let columns = try db.columns(in: spec.table).map(\.name)
                    .filter { $0 != "updatedAt" && !spec.localColumns.contains($0) }
                let changed = columns
                    .map { "OLD.\"\($0)\" IS NOT NEW.\"\($0)\"" }
                    .joined(separator: " OR ")

                try db.execute(sql: """
                    CREATE TRIGGER "\(spec.table)_sync_insert" AFTER INSERT ON \(quoted)
                    WHEN \(notApplying)
                    BEGIN \(enqueue("NEW")) END
                    """)
                try db.execute(sql: """
                    CREATE TRIGGER "\(spec.table)_sync_update" AFTER UPDATE ON \(quoted)
                    WHEN \(notApplying) AND (\(changed))
                    BEGIN \(enqueue("NEW")) END
                    """)
                try db.execute(sql: """
                    CREATE TRIGGER "\(spec.table)_sync_delete" AFTER DELETE ON \(quoted)
                    WHEN \(notApplying)
                    BEGIN \(enqueue("OLD")) END
                    """)
            }

            // A transaction's tags travel inside the transaction's record.
            for (event, row) in [("INSERT", "NEW"), ("DELETE", "OLD")] {
                try db.execute(sql: """
                    CREATE TRIGGER "transaction_tag_sync_\(event.lowercased())"
                    AFTER \(event) ON transaction_tag
                    WHEN \(notApplying)
                    BEGIN
                        INSERT OR REPLACE INTO sync_outbox (tableName, recordKey, changedAt)
                        VALUES ('transaction', \(row).transactionId, \(now));
                    END
                    """)
            }

            // Tombstones for Plaid-imported rows, whoever deletes them. The
            // Plaid sync forgets its own (a bank `removed` is not the user's
            // choice, and the posted row may reuse the id).
            try db.execute(sql: """
                CREATE TRIGGER "transaction_tombstone" AFTER DELETE ON "transaction"
                WHEN OLD.importSource = 'plaid'
                BEGIN
                    INSERT OR REPLACE INTO deleted_transaction (id, deletedAt)
                    VALUES (OLD.id, \(now));
                END
                """)
            try db.execute(sql: """
                CREATE TRIGGER "transaction_untombstone" AFTER INSERT ON "transaction"
                BEGIN
                    DELETE FROM deleted_transaction WHERE id = NEW.id;
                END
                """)
        }
    }
}

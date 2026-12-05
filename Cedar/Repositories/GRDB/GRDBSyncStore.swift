import Foundation
import GRDB

/// The GRDB side of iCloud sync (docs/sync.md). Reads the outbox the
/// migration-013 triggers fill, turns rows into `SyncRecord`s and back, and
/// keeps the sync engine's bookkeeping.
///
/// Rows travel as their stored SQLite values, column by column, so the
/// domain models stay out of it and a column added later syncs without
/// changes here. Rows written here (received from iCloud) run with
/// `sync_control.applying` set, so the triggers don't send them back out.
final class GRDBSyncStore: SyncStoreProtocol, @unchecked Sendable {

    /// A synced table. Listed in the order received rows are applied:
    /// parents before the rows that refer to them.
    private struct SyncedTable {
        let name: String
        /// Primary key columns; the record key joins their values with `|`.
        let keyColumns: [String]
        /// Columns that describe this device only and never travel.
        let localColumns: Set<String>
        /// A second unique column two devices can collide on.
        let uniqueColumn: String?

        var quoted: String { "\"\(name)\"" }
        var keyWhere: String { keyColumns.map { "\"\($0)\" = ?" }.joined(separator: " AND ") }
        var keyExpression: String { keyColumns.map { "\"\($0)\"" }.joined(separator: " || '|' || ") }

        func keyArguments(_ key: String) -> StatementArguments {
            if keyColumns.count == 1 { return [key] }
            let parts = key.split(separator: "|", maxSplits: keyColumns.count - 1).map(String.init)
            return StatementArguments(parts)
        }
    }

    private static let tables: [SyncedTable] = [
        SyncedTable(name: "category", keyColumns: ["id"], localColumns: [], uniqueColumn: nil),
        SyncedTable(name: "tag", keyColumns: ["id"], localColumns: [], uniqueColumn: nil),
        SyncedTable(name: "account", keyColumns: ["id"], localColumns: [], uniqueColumn: nil),
        SyncedTable(name: "asset", keyColumns: ["id"], localColumns: [], uniqueColumn: nil),
        SyncedTable(name: "liability", keyColumns: ["id"], localColumns: [], uniqueColumn: nil),
        SyncedTable(name: "rule", keyColumns: ["id"], localColumns: [], uniqueColumn: nil),
        SyncedTable(name: "budget", keyColumns: ["id"], localColumns: [], uniqueColumn: nil),
        SyncedTable(name: "plaid_connection", keyColumns: ["id"],
                    localColumns: ["syncStatus", "lastSyncedAt", "lastErrorMessage"],
                    uniqueColumn: "keychainTag"),
        SyncedTable(name: "plaid_account_link", keyColumns: ["id"],
                    localColumns: ["lastKnownBalance", "lastBalanceSyncAt"],
                    uniqueColumn: "plaidAccountId"),
        SyncedTable(name: "transaction", keyColumns: ["id"], localColumns: [],
                    uniqueColumn: "plaidTransactionId"),
        SyncedTable(name: "account_value_snapshot", keyColumns: ["accountId", "date"],
                    localColumns: [], uniqueColumn: nil),
    ]

    private static func table(named name: String) -> SyncedTable? {
        tables.first { $0.name == name }
    }

    private let db: AppDatabase
    private let observationLock = NSLock()
    private var observation: AnyDatabaseCancellable?

    init(db: AppDatabase) {
        self.db = db
    }

    // MARK: - Reading

    func schemaVersion() throws -> String {
        try read { db in try Self.schema(db) }
    }

    func outboxEntries() throws -> [SyncOutboxEntry] {
        try read { db in
            try Row.fetchAll(db, sql: "SELECT tableName, recordKey, changedAt FROM sync_outbox ORDER BY changedAt")
                .map { row in
                    SyncOutboxEntry(
                        recordName: SyncRecord.name(table: row["tableName"], key: row["recordKey"]),
                        changedAt: row["changedAt"])
                }
        }
    }

    func record(named recordName: String) throws -> SyncRecord? {
        let probe = SyncRecord(recordName: recordName, fields: [:], modifiedAt: Date(), schema: "")
        guard let table = Self.table(named: probe.table) else { return nil }
        let key = probe.key
        return try read { db in
            guard let row = try Row.fetchOne(
                db, sql: "SELECT * FROM \(table.quoted) WHERE \(table.keyWhere)",
                arguments: table.keyArguments(key))
            else { return nil }

            var fields: [String: SyncValue] = [:]
            for (column, value) in row where !table.localColumns.contains(column) {
                fields[column] = Self.syncValue(value)
            }
            if table.name == "transaction" {
                let tagIds = try String.fetchAll(
                    db, sql: "SELECT tagId FROM transaction_tag WHERE transactionId = ? ORDER BY tagId",
                    arguments: [key])
                fields[SyncRecord.tagsField] = .text(tagIds.joined(separator: ","))
            }
            let changedAt = try Date.fetchOne(
                db, sql: "SELECT changedAt FROM sync_outbox WHERE tableName = ? AND recordKey = ?",
                arguments: [table.name, key])
            let meta = try Row.fetchOne(
                db, sql: "SELECT systemFields, modifiedAt FROM sync_record_meta WHERE recordName = ?",
                arguments: [recordName])
            return SyncRecord(
                recordName: recordName,
                fields: fields,
                modifiedAt: changedAt ?? meta?["modifiedAt"] ?? Date(),
                schema: try Self.schema(db),
                systemFields: meta?["systemFields"])
        }
    }

    func systemFields(recordName: String) throws -> Data? {
        try read { db in
            try Data.fetchOne(db, sql: "SELECT systemFields FROM sync_record_meta WHERE recordName = ?",
                              arguments: [recordName])
        }
    }

    func forgetSystemFields(recordName: String) throws {
        try write { db in
            try db.execute(sql: "UPDATE sync_record_meta SET systemFields = NULL WHERE recordName = ?",
                           arguments: [recordName])
        }
    }

    // MARK: - After sending

    func markSent(recordName: String, systemFields: Data?, modifiedAt: Date) throws {
        let probe = SyncRecord(recordName: recordName, fields: [:], modifiedAt: modifiedAt, schema: "")
        try write { db in
            try db.execute(
                sql: """
                    DELETE FROM sync_outbox
                    WHERE tableName = ? AND recordKey = ? AND changedAt <= ?
                    """,
                arguments: [probe.table, probe.key, modifiedAt])
            try Self.storeMeta(recordName, systemFields: systemFields, modifiedAt: modifiedAt, db)
        }
    }

    func markDeleted(recordName: String) throws {
        let probe = SyncRecord(recordName: recordName, fields: [:], modifiedAt: Date(), schema: "")
        try write { db in
            try db.execute(sql: "DELETE FROM sync_outbox WHERE tableName = ? AND recordKey = ?",
                           arguments: [probe.table, probe.key])
            try db.execute(sql: "DELETE FROM sync_record_meta WHERE recordName = ?", arguments: [recordName])
        }
    }

    // MARK: - Applying what iCloud sent

    func apply(_ records: [SyncRecord], deletions: [String]) throws -> SyncApplyOutcome {
        var outcome = try applyBatch(records, deletions: deletions)
        // Something new arrived: a held-back row may have its parent now.
        if outcome.applied > 0 {
            outcome.add(try retryDeferred())
        }
        return outcome
    }

    func retryDeferred() throws -> SyncApplyOutcome {
        let held: [SyncRecord] = try write { db in
            let payloads = try Data.fetchAll(db, sql: "SELECT payload FROM sync_deferred")
            try db.execute(sql: "DELETE FROM sync_deferred")
            return payloads.compactMap { try? JSONDecoder().decode(SyncRecord.self, from: $0) }
        }
        guard !held.isEmpty else { return SyncApplyOutcome() }
        return try applyBatch(held, deletions: [])
    }

    private func applyBatch(_ records: [SyncRecord], deletions: [String]) throws -> SyncApplyOutcome {
        let order = Dictionary(uniqueKeysWithValues: Self.tables.enumerated().map { ($1.name, $0) })
        let sorted = records.sorted {
            (order[$0.table] ?? Int.max) < (order[$1.table] ?? Int.max)
        }
        return try write { db in
            try db.execute(sql: "UPDATE sync_control SET applying = 1 WHERE id = 1")
            defer { try? db.execute(sql: "UPDATE sync_control SET applying = 0 WHERE id = 1") }

            let localSchema = try Self.schema(db)
            var outcome = SyncApplyOutcome()
            for record in sorted {
                outcome.add(try Self.applyOne(record, localSchema: localSchema, db))
            }
            for recordName in deletions {
                if try Self.deleteOne(recordName, db) { outcome.deleted += 1 }
            }
            return outcome
        }
    }

    private static func applyOne(
        _ record: SyncRecord, localSchema: String, _ db: Database
    ) throws -> SyncApplyOutcome {
        // A table or schema this build doesn't know: hold it until the app
        // is updated rather than write half a row.
        guard let table = table(named: record.table), record.schema <= localSchema else {
            try deferRecord(record, reason: "newer-schema", db)
            return SyncApplyOutcome(deferred: 1, needsNewerApp: true)
        }
        let key = record.key

        // Last writer wins. Changed here after the incoming version: keep
        // ours (it is queued to send), but take the server's change tag so
        // that send doesn't bounce as a conflict.
        let pending = try Date.fetchOne(
            db, sql: "SELECT changedAt FROM sync_outbox WHERE tableName = ? AND recordKey = ?",
            arguments: [table.name, key])
        if let pending, pending > record.modifiedAt {
            try storeMeta(record.recordName, systemFields: record.systemFields, modifiedAt: nil, db)
            return SyncApplyOutcome(keptLocal: 1)
        }

        do {
            try upsert(record, into: table, db)
        } catch let error as DatabaseError where error.extendedResultCode == .SQLITE_CONSTRAINT_FOREIGNKEY {
            try deferRecord(record, reason: "missing-parent", db)
            return SyncApplyOutcome(deferred: 1)
        } catch let error as DatabaseError where error.extendedResultCode == .SQLITE_CONSTRAINT_UNIQUE {
            // The same bank row or login recorded under two ids — two devices
            // imported it before either heard from the other. Both devices
            // keep the smaller id, and the other is deleted everywhere.
            guard let column = table.uniqueColumn,
                  let value = record.fields[column],
                  let localId = try String.fetchOne(
                      db, sql: "SELECT id FROM \(table.quoted) WHERE \"\(column)\" = ?",
                      arguments: [dbValue(value)])
            else { throw error }
            if key < localId {
                try deleteRow(table, key: localId, db)
                try enqueue(table.name, key: localId, db)
                try upsert(record, into: table, db)
            } else {
                // Not stored here, so sending it means deleting it.
                try enqueue(table.name, key: key, db)
                return SyncApplyOutcome(keptLocal: 1)
            }
        }

        if pending != nil {
            try db.execute(sql: "DELETE FROM sync_outbox WHERE tableName = ? AND recordKey = ?",
                           arguments: [table.name, key])
        }
        try storeMeta(record.recordName, systemFields: record.systemFields,
                      modifiedAt: record.modifiedAt, db)
        return SyncApplyOutcome(applied: 1)
    }

    private static func upsert(_ record: SyncRecord, into table: SyncedTable, _ db: Database) throws {
        let key = record.key
        let known = Set(try db.columns(in: table.name).map(\.name))
        var values: [(String, DatabaseValue)] = record.fields.compactMap { column, value in
            guard known.contains(column), !table.localColumns.contains(column) else { return nil }
            return (column, dbValue(value))
        }

        let existing = try Row.fetchOne(
            db, sql: "SELECT * FROM \(table.quoted) WHERE \(table.keyWhere)",
            arguments: table.keyArguments(key))
        if table.name == "plaid_connection" {
            if let existing {
                // Each device keeps its own place in Plaid's feed. A
                // connection's cursor only travels to a device that has none:
                // one adopting the ledger, which must not re-import (and so
                // resurrect) rows deleted before it joined.
                if !(existing["cursor"] as DatabaseValue).isNull {
                    values.removeAll { $0.0 == "cursor" }
                }
            } else {
                values.append(("syncStatus", "idle".databaseValue))
            }
        }

        let columns = values.map { "\"\($0.0)\"" }
        let updates = values
            .filter { !table.keyColumns.contains($0.0) }
            .map { "\"\($0.0)\" = excluded.\"\($0.0)\"" }
        let conflict = updates.isEmpty ? "DO NOTHING" : "DO UPDATE SET " + updates.joined(separator: ", ")
        try db.execute(
            sql: """
                INSERT INTO \(table.quoted) (\(columns.joined(separator: ", ")))
                VALUES (\(Array(repeating: "?", count: values.count).joined(separator: ", ")))
                ON CONFLICT(\(table.keyColumns.map { "\"\($0)\"" }.joined(separator: ", "))) \(conflict)
                """,
            arguments: StatementArguments(values.map(\.1)))

        if table.name == "transaction", case .text(let joined)? = record.fields[SyncRecord.tagsField] {
            try db.execute(sql: "DELETE FROM transaction_tag WHERE transactionId = ?", arguments: [key])
            for tagId in joined.split(separator: ",") {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO transaction_tag (transactionId, tagId) VALUES (?, ?)",
                    arguments: [key, String(tagId)])
            }
        }
    }

    private static func deleteOne(_ recordName: String, _ db: Database) throws -> Bool {
        let probe = SyncRecord(recordName: recordName, fields: [:], modifiedAt: Date(), schema: "")
        guard let table = table(named: probe.table) else { return false }
        try deleteRow(table, key: probe.key, db)
        let deleted = db.changesCount > 0
        try db.execute(sql: "DELETE FROM sync_outbox WHERE tableName = ? AND recordKey = ?",
                       arguments: [table.name, probe.key])
        try db.execute(sql: "DELETE FROM sync_record_meta WHERE recordName = ?", arguments: [recordName])
        try db.execute(sql: "DELETE FROM sync_deferred WHERE recordName = ?", arguments: [recordName])
        return deleted
    }

    private static func deleteRow(_ table: SyncedTable, key: String, _ db: Database) throws {
        if table.name == "transaction" {
            try db.execute(sql: "DELETE FROM transaction_tag WHERE transactionId = ?", arguments: [key])
        }
        try db.execute(sql: "DELETE FROM \(table.quoted) WHERE \(table.keyWhere)",
                       arguments: table.keyArguments(key))
    }

    private static func deferRecord(_ record: SyncRecord, reason: String, _ db: Database) throws {
        try db.execute(
            sql: """
                INSERT OR REPLACE INTO sync_deferred (recordName, payload, reason, deferredAt)
                VALUES (?, ?, ?, ?)
                """,
            arguments: [record.recordName, try JSONEncoder().encode(record), reason, Date()])
    }

    private static func enqueue(_ table: String, key: String, _ db: Database) throws {
        try db.execute(
            sql: "INSERT OR REPLACE INTO sync_outbox (tableName, recordKey, changedAt) VALUES (?, ?, ?)",
            arguments: [table, key, Date()])
    }

    private static func storeMeta(
        _ recordName: String, systemFields: Data?, modifiedAt: Date?, _ db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO sync_record_meta (recordName, systemFields, modifiedAt) VALUES (?, ?, ?)
                ON CONFLICT(recordName) DO UPDATE SET
                    systemFields = COALESCE(excluded.systemFields, systemFields),
                    modifiedAt = COALESCE(excluded.modifiedAt, modifiedAt)
                """,
            arguments: [recordName, systemFields, modifiedAt])
    }

    // MARK: - Turning sync on and off

    func enqueueAll() throws {
        try write { db in
            for table in Self.tables {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO sync_outbox (tableName, recordKey, changedAt)
                    SELECT '\(table.name)', \(table.keyExpression), strftime('%Y-%m-%d %H:%M:%f', 'now')
                    FROM \(table.quoted)
                    """)
            }
        }
    }

    func resetForAdoption() throws {
        try write { db in
            try db.execute(sql: "UPDATE sync_control SET applying = 1 WHERE id = 1")
            defer { try? db.execute(sql: "UPDATE sync_control SET applying = 0 WHERE id = 1") }
            // Children first; holdings are this device's own but belong to
            // accounts that are about to go.
            for table in [
                "transaction_tag", "transaction", "budget", "rule", "plaid_account_link",
                "plaid_connection", "account_value_snapshot", "investment_holding",
                "asset", "liability", "account", "tag", "category",
                "sync_outbox", "sync_record_meta", "sync_state", "sync_deferred",
                "deleted_transaction", "plaid_parked_transaction",
            ] {
                try db.execute(sql: "DELETE FROM \"\(table)\"")
            }
        }
    }

    func forgetSyncState() throws {
        try write { db in
            for table in ["sync_state", "sync_record_meta", "sync_deferred"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
        }
    }

    // MARK: - Engine state

    func loadState(key: String) throws -> Data? {
        try read { db in
            try Data.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = ?", arguments: [key])
        }
    }

    func saveState(_ data: Data?, key: String) throws {
        try write { db in
            if let data {
                try db.execute(sql: "INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)",
                               arguments: [key, data])
            } else {
                try db.execute(sql: "DELETE FROM sync_state WHERE key = ?", arguments: [key])
            }
        }
    }

    func observeOutbox(_ onChange: @escaping @Sendable () -> Void) {
        let cancellable = DatabaseRegionObservation(tracking: Table("sync_outbox"))
            .start(in: db.queue, onError: { _ in }, onChange: { _ in onChange() })
        observationLock.lock()
        observation = cancellable
        observationLock.unlock()
    }

    // MARK: - Helpers

    private static func schema(_ db: Database) throws -> String {
        try String.fetchOne(db, sql: "SELECT MAX(identifier) FROM grdb_migrations") ?? ""
    }

    private static func syncValue(_ value: DatabaseValue) -> SyncValue {
        switch value.storage {
        case .null: return .null
        case .int64(let v): return .integer(v)
        case .double(let v): return .real(v)
        case .string(let v): return .text(v)
        case .blob(let v): return .blob(v)
        }
    }

    private static func dbValue(_ value: SyncValue) -> DatabaseValue {
        switch value {
        case .null: return .null
        case .integer(let v): return v.databaseValue
        case .real(let v): return v.databaseValue
        case .text(let v): return v.databaseValue
        case .blob(let v): return v.databaseValue
        }
    }

    private func read<T>(_ body: (Database) throws -> T) throws -> T {
        do { return try db.queue.read(body) } catch { throw AppError.databaseError(error) }
    }

    private func write<T>(_ body: (Database) throws -> T) throws -> T {
        do { return try db.queue.write(body) } catch { throw AppError.databaseError(error) }
    }
}

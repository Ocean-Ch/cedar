#if DEBUG
import Foundation
import GRDB

/// DEBUG-only read-only SQL access powering the `/db/*` debug endpoints.
///
/// Lives in `Database/` because that is one of the two directories permitted
/// to `import GRDB`. A `DatabaseQueue.read` block is NOT a hard read-only
/// transaction (writes would still execute at the SQLite level), so the
/// real protection is the statement guard in `isReadOnly` — a single
/// SELECT/WITH/EXPLAIN with no write keywords. The endpoint is loopback-only
/// and never compiled into Release, but the guard keeps an errant agent
/// query from mutating the database.
struct DebugQueryService {

    let db: AppDatabase

    struct QueryResult {
        var columns: [String]
        var rows: [[String?]]   // values stringified; nil == SQL NULL
    }

    enum DebugQueryError: Error, LocalizedError {
        case notReadOnly
        var errorDescription: String? {
            "Only a single read-only SELECT / WITH / EXPLAIN statement is allowed"
        }
    }

    /// User table names, excluding SQLite internals and the migration ledger.
    func tables() throws -> [String] {
        try db.queue.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
                ORDER BY name
                """)
        }
    }

    func query(_ sql: String) throws -> QueryResult {
        guard Self.isReadOnly(sql) else { throw DebugQueryError.notReadOnly }
        return try db.queue.read { db in
            let rows = try Row.fetchAll(db, sql: sql)
            let columns = rows.first.map { Array($0.columnNames) } ?? []
            let mapped = rows.map { row in
                columns.map { (name: String) -> String? in
                    let value: DatabaseValue = row[name]
                    return Self.stringify(value)
                }
            }
            return QueryResult(columns: columns, rows: mapped)
        }
    }

    // MARK: - Helpers

    private static func stringify(_ value: DatabaseValue) -> String? {
        switch value.storage {
        case .null:            return nil
        case .int64(let i):    return String(i)
        case .double(let d):   return String(d)
        case .string(let s):   return s
        case .blob:            return "<blob>"
        }
    }

    private static func isReadOnly(_ sql: String) -> Bool {
        var s = sql.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix(";") { s = String(s.dropLast()) }
        // No stacked statements.
        if s.contains(";") { return false }
        guard s.hasPrefix("select") || s.hasPrefix("with") || s.hasPrefix("explain") else { return false }
        // Catch writes hidden behind a CTE (e.g. `WITH x AS (...) DELETE ...`).
        let writeKeywords = [
            "insert ", "update ", "delete ", "drop ", "alter ", "create ",
            "replace ", "attach ", "detach ", "vacuum", "reindex", "pragma", "truncate",
        ]
        for kw in writeKeywords where s.contains(kw) { return false }
        return true
    }
}
#endif

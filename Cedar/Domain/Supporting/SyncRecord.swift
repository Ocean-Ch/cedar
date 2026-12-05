import Foundation

/// One synced row as it travels to and from iCloud: which table and row it
/// is, its columns, when it last changed, and the schema of the app that
/// wrote it. Storage-neutral: the GRDB store builds and applies these, the
/// CloudKit engine maps them to `CKRecord`s. See docs/sync.md.
struct SyncRecord: Equatable, Sendable, Codable {
    /// `<table>/<key>`, unique across the zone. The key is the row's id, or
    /// `<accountId>|<date>` for an account value snapshot.
    var recordName: String
    var fields: [String: SyncValue]
    /// When the row last changed on the device that wrote it. Last writer wins.
    var modifiedAt: Date
    /// The writer's newest migration id. A device older than this defers the
    /// record until it is updated, instead of half-applying columns it lacks.
    var schema: String
    /// CloudKit's archived system fields (its change tag) when known.
    var systemFields: Data?

    /// The pseudo-column carrying a transaction's tag ids, comma-separated.
    static let tagsField = "__tags"

    static func name(table: String, key: String) -> String { "\(table)/\(key)" }

    var table: String { String(recordName.prefix { $0 != "/" }) }

    var key: String {
        guard let slash = recordName.firstIndex(of: "/") else { return "" }
        return String(recordName[recordName.index(after: slash)...])
    }

    func encodedFields() throws -> Data {
        try JSONEncoder().encode(fields)
    }

    static func decodeFields(_ data: Data) throws -> [String: SyncValue] {
        try JSONDecoder().decode([String: SyncValue].self, from: data)
    }
}

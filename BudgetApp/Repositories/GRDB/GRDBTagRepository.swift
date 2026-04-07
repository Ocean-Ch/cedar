import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension Tag: FetchableRecord, PersistableRecord {
    static let databaseTableName = "tag"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let name = Column("name")
    }

    init(row: Row) throws {
        id = UUID(uuidString: row["id"])!
        createdAt = row["createdAt"]
        name = row["name"]
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["name"] = name
    }
}

// Internal join-table record — not a domain model.
private struct TransactionTag: FetchableRecord, PersistableRecord {
    static let databaseTableName = "transaction_tag"

    let transactionId: String
    let tagId: String

    init(row: Row) {
        transactionId = row["transactionId"]
        tagId = row["tagId"]
    }

    func encode(to container: inout PersistenceContainer) {
        container["transactionId"] = transactionId
        container["tagId"] = tagId
    }
}

/// GRDB-backed implementation of TagRepositoryProtocol.
class GRDBTagRepository: TagRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [Tag] {
        do {
            return try db.queue.read { dbConn in
                try Tag.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> Tag? {
        do {
            return try db.queue.read { dbConn in
                try Tag.filter(Tag.Columns.id == id.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ tag: Tag) throws {
        do {
            _ = try db.queue.write { dbConn in
                try tag.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try dbConn.execute(
                    sql: "DELETE FROM transaction_tag WHERE tagId = ?",
                    arguments: [id.uuidString]
                )
                try Tag.filter(Tag.Columns.id == id.uuidString).deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetchTags(for transactionId: UUID) throws -> [Tag] {
        do {
            return try db.queue.read { dbConn in
                let tagIds = try Row.fetchAll(
                    dbConn,
                    sql: "SELECT tagId FROM transaction_tag WHERE transactionId = ?",
                    arguments: [transactionId.uuidString]
                ).map { row -> String in row["tagId"] }
                return try Tag.filter(tagIds.contains(Tag.Columns.id)).fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func setTags(_ tagIds: [UUID], for transactionId: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try dbConn.execute(
                    sql: "DELETE FROM transaction_tag WHERE transactionId = ?",
                    arguments: [transactionId.uuidString]
                )
                for tagId in tagIds {
                    try dbConn.execute(
                        sql: "INSERT INTO transaction_tag (transactionId, tagId) VALUES (?, ?)",
                        arguments: [transactionId.uuidString, tagId.uuidString]
                    )
                }
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

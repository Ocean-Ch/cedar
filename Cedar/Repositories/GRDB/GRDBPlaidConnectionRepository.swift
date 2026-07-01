import Foundation
import GRDB

extension PlaidConnection: FetchableRecord, PersistableRecord {
    static let databaseTableName = "plaid_connection"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let institutionId = Column("institutionId")
        static let institutionName = Column("institutionName")
        static let keychainTag = Column("keychainTag")
        static let cursor = Column("cursor")
        static let lastSyncedAt = Column("lastSyncedAt")
        static let syncStatus = Column("syncStatus")
        static let lastErrorMessage = Column("lastErrorMessage")
    }

    init(row: Row) throws {
        let id = UUID(uuidString: row["id"])!
        let createdAt: Date = row["createdAt"]
        let institutionId: String = row["institutionId"]
        let institutionName: String = row["institutionName"]
        let keychainTag: String = row["keychainTag"]
        let cursor: String? = row["cursor"]
        let lastSyncedAt: Date? = row["lastSyncedAt"]
        let statusString: String = row["syncStatus"]
        let lastErrorMessage: String? = row["lastErrorMessage"]
        self.init(
            id: id,
            createdAt: createdAt,
            institutionId: institutionId,
            institutionName: institutionName,
            keychainTag: keychainTag,
            cursor: cursor,
            lastSyncedAt: lastSyncedAt,
            syncStatus: PlaidSyncStatus(rawValue: statusString) ?? .idle,
            lastErrorMessage: lastErrorMessage
        )
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["institutionId"] = institutionId
        container["institutionName"] = institutionName
        container["keychainTag"] = keychainTag
        container["cursor"] = cursor
        container["lastSyncedAt"] = lastSyncedAt
        container["syncStatus"] = syncStatus.rawValue
        container["lastErrorMessage"] = lastErrorMessage
    }
}

/// GRDB-backed implementation of PlaidConnectionRepositoryProtocol.
class GRDBPlaidConnectionRepository: PlaidConnectionRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [PlaidConnection] {
        do {
            return try db.queue.read { dbConn in
                try PlaidConnection
                    .order(PlaidConnection.Columns.createdAt.asc)
                    .fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> PlaidConnection? {
        do {
            return try db.queue.read { dbConn in
                try PlaidConnection
                    .filter(PlaidConnection.Columns.id == id.uuidString)
                    .fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ connection: PlaidConnection) throws {
        do {
            _ = try db.queue.write { dbConn in
                try connection.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try PlaidConnection
                    .filter(PlaidConnection.Columns.id == id.uuidString)
                    .deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

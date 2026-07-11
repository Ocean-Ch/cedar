import Foundation
import GRDB

extension PlaidAccountLink: FetchableRecord, PersistableRecord {
    static let databaseTableName = "plaid_account_link"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let plaidAccountId = Column("plaidAccountId")
        static let plaidConnectionId = Column("plaidConnectionId")
        static let cedarAccountId = Column("cedarAccountId")
        static let plaidAccountName = Column("plaidAccountName")
        static let plaidAccountType = Column("plaidAccountType")
        static let plaidAccountSubtype = Column("plaidAccountSubtype")
        static let lastKnownBalance = Column("lastKnownBalance")
        static let lastBalanceSyncAt = Column("lastBalanceSyncAt")
    }

    init(row: Row) throws {
        let id = UUID(uuidString: row["id"])!
        let createdAt: Date = row["createdAt"]
        let plaidAccountId: String = row["plaidAccountId"]
        let plaidConnectionId = UUID(uuidString: row["plaidConnectionId"])!
        let cedarAccountId = UUID(uuidString: row["cedarAccountId"])!
        let plaidAccountName: String = row["plaidAccountName"]
        let plaidAccountType: String = row["plaidAccountType"]
        let plaidAccountSubtype: String = row["plaidAccountSubtype"]
        let lastKnownBalance = (row["lastKnownBalance"] as String?).flatMap { Decimal(string: $0) }
        let lastBalanceSyncAt: Date? = row["lastBalanceSyncAt"]
        self.init(
            id: id,
            createdAt: createdAt,
            plaidAccountId: plaidAccountId,
            plaidConnectionId: plaidConnectionId,
            cedarAccountId: cedarAccountId,
            plaidAccountName: plaidAccountName,
            plaidAccountType: plaidAccountType,
            plaidAccountSubtype: plaidAccountSubtype,
            lastKnownBalance: lastKnownBalance,
            lastBalanceSyncAt: lastBalanceSyncAt
        )
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["plaidAccountId"] = plaidAccountId
        container["plaidConnectionId"] = plaidConnectionId.uuidString
        container["cedarAccountId"] = cedarAccountId.uuidString
        container["plaidAccountName"] = plaidAccountName
        container["plaidAccountType"] = plaidAccountType
        container["plaidAccountSubtype"] = plaidAccountSubtype
        container["lastKnownBalance"] = lastKnownBalance.map { "\($0)" }
        container["lastBalanceSyncAt"] = lastBalanceSyncAt
    }
}

/// GRDB-backed implementation of PlaidAccountLinkRepositoryProtocol.
class GRDBPlaidAccountLinkRepository: PlaidAccountLinkRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [PlaidAccountLink] {
        do {
            return try db.queue.read { dbConn in
                try PlaidAccountLink.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(connectionId: UUID) throws -> [PlaidAccountLink] {
        do {
            return try db.queue.read { dbConn in
                try PlaidAccountLink
                    .filter(PlaidAccountLink.Columns.plaidConnectionId == connectionId.uuidString)
                    .fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(plaidAccountId: String) throws -> PlaidAccountLink? {
        do {
            return try db.queue.read { dbConn in
                try PlaidAccountLink
                    .filter(PlaidAccountLink.Columns.plaidAccountId == plaidAccountId)
                    .fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ link: PlaidAccountLink) throws {
        do {
            _ = try db.queue.write { dbConn in
                try link.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try PlaidAccountLink
                    .filter(PlaidAccountLink.Columns.id == id.uuidString)
                    .deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func deleteAll(connectionId: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try PlaidAccountLink
                    .filter(PlaidAccountLink.Columns.plaidConnectionId == connectionId.uuidString)
                    .deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

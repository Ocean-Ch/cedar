import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension Liability: FetchableRecord, PersistableRecord {
    static let databaseTableName = "liability"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let name = Column("name")
        static let type = Column("type")
        static let originalAmount = Column("originalAmount")
        static let currentBalance = Column("currentBalance")
        static let interestRate = Column("interestRate")
        static let linkedAssetId = Column("linkedAssetId")
        static let linkedAccountId = Column("linkedAccountId")
        static let notes = Column("notes")
    }

    init(row: Row) throws {
        id = UUID(uuidString: row["id"])!
        createdAt = row["createdAt"]
        name = row["name"]
        let typeString: String = row["type"]
        type = LiabilityType(rawValue: typeString) ?? .other
        let originalAmountString: String = row["originalAmount"]
        originalAmount = Decimal(string: originalAmountString) ?? 0
        let currentBalanceString: String = row["currentBalance"]
        currentBalance = Decimal(string: currentBalanceString) ?? 0
        let interestRateString: String? = row["interestRate"]
        interestRate = interestRateString.flatMap { Decimal(string: $0) }
        linkedAssetId = (row["linkedAssetId"] as String?).flatMap(UUID.init(uuidString:))
        linkedAccountId = (row["linkedAccountId"] as String?).flatMap(UUID.init(uuidString:))
        notes = row["notes"]
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["name"] = name
        container["type"] = type.rawValue
        container["originalAmount"] = "\(originalAmount)"
        container["currentBalance"] = "\(currentBalance)"
        container["interestRate"] = interestRate.map { "\($0)" }
        container["linkedAssetId"] = linkedAssetId?.uuidString
        container["linkedAccountId"] = linkedAccountId?.uuidString
        container["notes"] = notes
    }
}

/// GRDB-backed implementation of LiabilityRepositoryProtocol.
class GRDBLiabilityRepository: LiabilityRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [Liability] {
        do {
            return try db.queue.read { dbConn in
                try Liability.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> Liability? {
        do {
            return try db.queue.read { dbConn in
                try Liability.filter(Liability.Columns.id == id.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ liability: Liability) throws {
        do {
            _ = try db.queue.write { dbConn in
                try liability.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try Liability.filter(Liability.Columns.id == id.uuidString).deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func updateBalance(id: UUID, newBalance: Decimal) throws {
        do {
            _ = try db.queue.write { dbConn in
                try dbConn.execute(
                    sql: "UPDATE liability SET currentBalance = ? WHERE id = ?",
                    arguments: ["\(newBalance)", id.uuidString]
                )
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

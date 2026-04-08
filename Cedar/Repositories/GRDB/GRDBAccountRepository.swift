import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension Account: FetchableRecord, PersistableRecord {
    static let databaseTableName = "account"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let name = Column("name")
        static let type = Column("type")
        static let currency = Column("currency")
        static let balance = Column("balance")
    }

    init(row: Row) throws {
        id = UUID(uuidString: row["id"])!
        createdAt = row["createdAt"]
        name = row["name"]
        let typeString: String = row["type"]
        type = AccountType(rawValue: typeString) ?? .chequing
        currency = row["currency"]
        let balanceString: String = row["balance"]
        balance = Decimal(string: balanceString) ?? 0
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["name"] = name
        container["type"] = type.rawValue
        container["currency"] = currency
        container["balance"] = "\(balance)"
    }
}

/// GRDB-backed implementation of AccountRepositoryProtocol.
class GRDBAccountRepository: AccountRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [Account] {
        do {
            return try db.queue.read { dbConn in
                try Account.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> Account? {
        do {
            return try db.queue.read { dbConn in
                try Account.filter(Account.Columns.id == id.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ account: Account) throws {
        do {
            _ = try db.queue.write { dbConn in
                try account.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try Account.filter(Account.Columns.id == id.uuidString).deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func updateBalance(id: UUID, newBalance: Decimal) throws {
        do {
            _ = try db.queue.write { dbConn in
                try dbConn.execute(
                    sql: "UPDATE account SET balance = ? WHERE id = ?",
                    arguments: ["\(newBalance)", id.uuidString]
                )
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

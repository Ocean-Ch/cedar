import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension Budget: FetchableRecord, PersistableRecord {
    static let databaseTableName = "budget"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let categoryId = Column("categoryId")
        static let amount = Column("amount")
        static let period = Column("period")
        static let startDate = Column("startDate")
        static let endDate = Column("endDate")
        static let rollover = Column("rollover")
        static let alertThreshold = Column("alertThreshold")
    }

    init(row: Row) throws {
        id = UUID(uuidString: row["id"])!
        createdAt = row["createdAt"]
        categoryId = UUID(uuidString: row["categoryId"])!
        let amountString: String = row["amount"]
        amount = Decimal(string: amountString) ?? 0
        let periodString: String = row["period"]
        period = BudgetPeriod(rawValue: periodString) ?? .monthly
        startDate = row["startDate"]
        endDate = row["endDate"]
        rollover = row["rollover"]
        let thresholdString: String = row["alertThreshold"]
        alertThreshold = Decimal(string: thresholdString) ?? 0
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["categoryId"] = categoryId.uuidString
        container["amount"] = "\(amount)"
        container["period"] = period.rawValue
        container["startDate"] = startDate
        container["endDate"] = endDate
        container["rollover"] = rollover
        container["alertThreshold"] = "\(alertThreshold)"
    }
}

/// GRDB-backed implementation of BudgetRepositoryProtocol.
class GRDBBudgetRepository: BudgetRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [Budget] {
        do {
            return try db.queue.read { dbConn in
                try Budget.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> Budget? {
        do {
            return try db.queue.read { dbConn in
                try Budget.filter(Budget.Columns.id == id.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(categoryId: UUID) throws -> Budget? {
        do {
            return try db.queue.read { dbConn in
                try Budget.filter(Budget.Columns.categoryId == categoryId.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ budget: Budget) throws {
        do {
            _ = try db.queue.write { dbConn in
                try budget.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try Budget.filter(Budget.Columns.id == id.uuidString).deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

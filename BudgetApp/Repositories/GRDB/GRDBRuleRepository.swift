import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension Rule: FetchableRecord, PersistableRecord {
    static let databaseTableName = "rule"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let name = Column("name")
        static let condition = Column("condition")
        static let action = Column("action")
        static let priority = Column("priority")
        static let isActive = Column("isActive")
    }

    init(row: Row) throws {
        id = UUID(uuidString: row["id"])!
        createdAt = row["createdAt"]
        name = row["name"]
        let conditionJSON: String = row["condition"]
        let actionJSON: String = row["action"]
        let decoder = JSONDecoder()
        condition = try decoder.decode(RuleCondition.self, from: Data(conditionJSON.utf8))
        action = try decoder.decode(RuleAction.self, from: Data(actionJSON.utf8))
        priority = row["priority"]
        isActive = row["isActive"]
    }

    func encode(to container: inout PersistenceContainer) throws {
        let encoder = JSONEncoder()
        let conditionData = try encoder.encode(condition)
        let actionData = try encoder.encode(action)
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["name"] = name
        container["condition"] = String(data: conditionData, encoding: .utf8)
        container["action"] = String(data: actionData, encoding: .utf8)
        container["priority"] = priority
        container["isActive"] = isActive
    }
}

/// GRDB-backed implementation of RuleRepositoryProtocol.
class GRDBRuleRepository: RuleRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [Rule] {
        do {
            return try db.queue.read { dbConn in
                try Rule.order(Rule.Columns.priority.asc).fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetchActive() throws -> [Rule] {
        do {
            return try db.queue.read { dbConn in
                try Rule.filter(Rule.Columns.isActive == true)
                    .order(Rule.Columns.priority.asc)
                    .fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> Rule? {
        do {
            return try db.queue.read { dbConn in
                try Rule.filter(Rule.Columns.id == id.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ rule: Rule) throws {
        do {
            _ = try db.queue.write { dbConn in
                try rule.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try Rule.filter(Rule.Columns.id == id.uuidString).deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func updatePriorities(_ orderedIds: [UUID]) throws {
        do {
            _ = try db.queue.write { dbConn in
                for (index, id) in orderedIds.enumerated() {
                    try dbConn.execute(
                        sql: "UPDATE rule SET priority = ? WHERE id = ?",
                        arguments: [index, id.uuidString]
                    )
                }
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension Category: FetchableRecord, PersistableRecord {
    static let databaseTableName = "category"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let name = Column("name")
        static let color = Column("color")
        static let icon = Column("icon")
        static let parentCategoryId = Column("parentCategoryId")
        static let isSystem = Column("isSystem")
        static let kind = Column("kind")
    }

    init(row: Row) throws {
        id = UUID(uuidString: row["id"])!
        createdAt = row["createdAt"]
        name = row["name"]
        color = row["color"]
        icon = row["icon"]
        parentCategoryId = (row["parentCategoryId"] as String?).flatMap(UUID.init(uuidString:))
        isSystem = row["isSystem"]
        kind = CategoryKind(rawValue: row["kind"] ?? "expense") ?? .expense
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["name"] = name
        container["color"] = color
        container["icon"] = icon
        container["parentCategoryId"] = parentCategoryId?.uuidString
        container["isSystem"] = isSystem
        container["kind"] = kind.rawValue
    }
}

/// GRDB-backed implementation of CategoryRepositoryProtocol.
class GRDBCategoryRepository: CategoryRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [Category] {
        do {
            return try db.queue.read { dbConn in
                try Category.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> Category? {
        do {
            return try db.queue.read { dbConn in
                try Category.filter(Category.Columns.id == id.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetchChildren(of parentId: UUID) throws -> [Category] {
        do {
            return try db.queue.read { dbConn in
                try Category.filter(Category.Columns.parentCategoryId == parentId.uuidString).fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ category: Category) throws {
        do {
            _ = try db.queue.write { dbConn in
                try category.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try Category.filter(Category.Columns.id == id.uuidString).deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension Asset: FetchableRecord, PersistableRecord {
    static let databaseTableName = "asset"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let name = Column("name")
        static let type = Column("type")
        static let purchasePrice = Column("purchasePrice")
        static let purchaseDate = Column("purchaseDate")
        static let currentValue = Column("currentValue")
        static let valuationSource = Column("valuationSource")
        static let valuedAt = Column("valuedAt")
        static let metadata = Column("metadata")
        static let notes = Column("notes")
    }

    init(row: Row) throws {
        id = UUID(uuidString: row["id"])!
        createdAt = row["createdAt"]
        name = row["name"]
        let typeString: String = row["type"]
        type = AssetType(rawValue: typeString) ?? .other
        let purchasePriceString: String? = row["purchasePrice"]
        purchasePrice = purchasePriceString.flatMap { Decimal(string: $0) }
        purchaseDate = row["purchaseDate"]
        let currentValueString: String = row["currentValue"]
        currentValue = Decimal(string: currentValueString) ?? 0
        let sourceString: String = row["valuationSource"]
        valuationSource = ValuationSource(rawValue: sourceString) ?? .manual
        valuedAt = row["valuedAt"]
        let metadataJSON: String = row["metadata"]
        let decoder = JSONDecoder()
        metadata = (try? decoder.decode([String: String].self, from: Data(metadataJSON.utf8))) ?? [:]
        notes = row["notes"]
    }

    func encode(to container: inout PersistenceContainer) throws {
        let encoder = JSONEncoder()
        let metadataData = try encoder.encode(metadata)
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["name"] = name
        container["type"] = type.rawValue
        container["purchasePrice"] = purchasePrice.map { "\($0)" }
        container["purchaseDate"] = purchaseDate
        container["currentValue"] = "\(currentValue)"
        container["valuationSource"] = valuationSource.rawValue
        container["valuedAt"] = valuedAt
        container["metadata"] = String(data: metadataData, encoding: .utf8) ?? "{}"
        container["notes"] = notes
    }
}

/// GRDB-backed implementation of AssetRepositoryProtocol.
class GRDBAssetRepository: AssetRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [Asset] {
        do {
            return try db.queue.read { dbConn in
                try Asset.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> Asset? {
        do {
            return try db.queue.read { dbConn in
                try Asset.filter(Asset.Columns.id == id.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ asset: Asset) throws {
        do {
            _ = try db.queue.write { dbConn in
                try asset.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try Asset.filter(Asset.Columns.id == id.uuidString).deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func updateValuation(id: UUID, value: Decimal, source: ValuationSource) throws {
        do {
            _ = try db.queue.write { dbConn in
                try dbConn.execute(
                    sql: "UPDATE asset SET currentValue = ?, valuationSource = ?, valuedAt = ? WHERE id = ?",
                    arguments: ["\(value)", source.rawValue, Date(), id.uuidString]
                )
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

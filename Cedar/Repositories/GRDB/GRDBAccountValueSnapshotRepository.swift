import Foundation
import GRDB

extension AccountValueSnapshot: FetchableRecord, PersistableRecord {
    static let databaseTableName = "account_value_snapshot"

    enum Columns {
        static let accountId = Column("accountId")
        static let date = Column("date")
    }

    init(row: Row) throws {
        let valueString: String = row["value"]
        self.init(
            accountId: UUID(uuidString: row["accountId"])!,
            date: row["date"],
            value: Decimal(string: valueString) ?? 0,
            recordedAt: row["recordedAt"]
        )
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["accountId"] = accountId.uuidString
        container["date"] = date
        container["value"] = "\(value)"
        container["recordedAt"] = recordedAt
    }
}

/// GRDB-backed implementation of AccountValueSnapshotRepositoryProtocol.
class GRDBAccountValueSnapshotRepository: AccountValueSnapshotRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [AccountValueSnapshot] {
        do {
            return try db.queue.read { dbConn in
                try AccountValueSnapshot
                    .order(AccountValueSnapshot.Columns.date.asc)
                    .fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ snapshot: AccountValueSnapshot) throws {
        do {
            // `save` keys on the (accountId, date) primary key: an update when
            // that day already has a value, an insert otherwise.
            _ = try db.queue.write { dbConn in
                try snapshot.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

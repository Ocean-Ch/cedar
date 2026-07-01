import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension ExchangeRate: FetchableRecord, PersistableRecord {
    static let databaseTableName = "exchange_rate"

    enum Columns {
        static let base = Column("base")
        static let quote = Column("quote")
        static let rate = Column("rate")
        static let asOf = Column("asOf")
    }

    init(row: Row) throws {
        base = row["base"]
        quote = row["quote"]
        let rateString: String = row["rate"]
        rate = Decimal(string: rateString) ?? 0
        asOf = row["asOf"]
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["base"] = base
        container["quote"] = quote
        container["rate"] = "\(rate)"
        container["asOf"] = asOf
    }
}

/// GRDB-backed implementation of ExchangeRateRepositoryProtocol.
///
/// `@unchecked Sendable`: the only stored state is `db`, whose GRDB
/// `DatabaseQueue` is itself thread-safe (serializes all access), so this
/// handle is safe to share across isolation domains — required now that the
/// launch-time refresh runs off the main actor.
final class GRDBExchangeRateRepository: ExchangeRateRepositoryProtocol, @unchecked Sendable {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [ExchangeRate] {
        do {
            return try db.queue.read { dbConn in
                try ExchangeRate.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func upsert(_ rates: [ExchangeRate]) throws {
        do {
            try db.queue.write { dbConn in
                for rate in rates {
                    // save = update-or-insert on the (base, quote) primary key.
                    try rate.save(dbConn)
                }
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

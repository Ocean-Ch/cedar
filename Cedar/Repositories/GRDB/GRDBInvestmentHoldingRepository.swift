import Foundation
import GRDB

extension InvestmentHolding: FetchableRecord, PersistableRecord {
    static let databaseTableName = "investment_holding"

    enum Columns {
        static let accountId = Column("accountId")
        static let value = Column("value")
    }

    init(row: Row) throws {
        func decimal(_ column: String) -> Decimal {
            (row[column] as String?).flatMap { Decimal(string: $0) } ?? 0
        }
        self.init(
            id: UUID(uuidString: row["id"])!,
            accountId: UUID(uuidString: row["accountId"])!,
            securityId: row["securityId"],
            ticker: row["ticker"],
            name: row["name"],
            securityType: row["securityType"],
            quantity: decimal("quantity"),
            price: decimal("price"),
            value: decimal("value"),
            costBasis: (row["costBasis"] as String?).flatMap { Decimal(string: $0) },
            currency: row["currency"],
            asOf: row["asOf"]
        )
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["accountId"] = accountId.uuidString
        container["securityId"] = securityId
        container["ticker"] = ticker
        container["name"] = name
        container["securityType"] = securityType
        container["quantity"] = "\(quantity)"
        container["price"] = "\(price)"
        container["value"] = "\(value)"
        container["costBasis"] = costBasis.map { "\($0)" }
        container["currency"] = currency
        container["asOf"] = asOf
    }
}

/// GRDB-backed implementation of InvestmentHoldingRepositoryProtocol.
class GRDBInvestmentHoldingRepository: InvestmentHoldingRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [InvestmentHolding] {
        do {
            return try db.queue.read { dbConn in
                try InvestmentHolding.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(accountId: UUID) throws -> [InvestmentHolding] {
        do {
            return try db.queue.read { dbConn in
                try InvestmentHolding
                    .filter(InvestmentHolding.Columns.accountId == accountId.uuidString)
                    .fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func replace(accountId: UUID, with holdings: [InvestmentHolding]) throws {
        do {
            // One write transaction, so a reader never sees the account with
            // its old positions half-deleted.
            try db.queue.write { dbConn in
                try InvestmentHolding
                    .filter(InvestmentHolding.Columns.accountId == accountId.uuidString)
                    .deleteAll(dbConn)
                for holding in holdings {
                    try holding.insert(dbConn)
                }
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

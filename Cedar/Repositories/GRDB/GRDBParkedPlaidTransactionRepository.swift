import Foundation
import GRDB

class GRDBParkedPlaidTransactionRepository: ParkedPlaidTransactionRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll() throws -> [ParkedPlaidTransaction] {
        do {
            return try db.queue.read { dbConn in
                try Row.fetchAll(dbConn, sql: """
                    SELECT plaidTransactionId, plaidAccountId, payload, parkedAt
                    FROM plaid_parked_transaction ORDER BY parkedAt
                    """).map { row in
                    ParkedPlaidTransaction(
                        plaidTransactionId: row["plaidTransactionId"],
                        plaidAccountId: row["plaidAccountId"],
                        payload: row["payload"],
                        parkedAt: row["parkedAt"]
                    )
                }
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ parked: ParkedPlaidTransaction) throws {
        do {
            try db.queue.write { dbConn in
                try dbConn.execute(sql: """
                    INSERT OR REPLACE INTO plaid_parked_transaction
                        (plaidTransactionId, plaidAccountId, payload, parkedAt)
                    VALUES (?, ?, ?, ?)
                    """,
                    arguments: [parked.plaidTransactionId, parked.plaidAccountId,
                                parked.payload, parked.parkedAt])
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(plaidTransactionId: String) throws {
        do {
            try db.queue.write { dbConn in
                try dbConn.execute(
                    sql: "DELETE FROM plaid_parked_transaction WHERE plaidTransactionId = ?",
                    arguments: [plaidTransactionId])
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

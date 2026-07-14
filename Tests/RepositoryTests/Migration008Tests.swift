import XCTest
import GRDB
@testable import Cedar

/// Migration 008's backfill runs once against real user data, so it is tested
/// against a database migrated only through 007, seeded, and then migrated
/// forward — the exact upgrade path an existing install takes.
final class Migration008Tests: XCTestCase {

    func test_backfill_stampsPairedRowsManual() throws {
        let queue = try DatabaseQueue()

        var pre = DatabaseMigrator()
        Migration_001_InitialSchema.register(in: &pre)
        Migration_002_PlaidSchema.register(in: &pre)
        Migration_003_TransactionPlaidCategory.register(in: &pre)
        Migration_004_ExchangeRates.register(in: &pre)
        Migration_005_TransactionCategorySource.register(in: &pre)
        Migration_006_ClearReviewOnCategorized.register(in: &pre)
        Migration_007_PlaidLinkBalance.register(in: &pre)
        try pre.migrate(queue)

        let pairedId = UUID().uuidString
        let unpairedId = UUID().uuidString
        try queue.write { db in
            func insert(_ id: String, transferPairId: String?) throws {
                try db.execute(
                    sql: """
                        INSERT INTO "transaction"
                            (id, createdAt, accountId, amount, date, merchant,
                             transferPairId)
                        VALUES (?, ?, ?, '-10', ?, 'Merchant', ?)
                        """,
                    arguments: [id, Date(), UUID().uuidString, Date(), transferPairId])
            }
            try insert(pairedId, transferPairId: UUID().uuidString)
            try insert(unpairedId, transferPairId: nil)
        }

        var post = DatabaseMigrator()
        Migration_001_InitialSchema.register(in: &post)
        Migration_002_PlaidSchema.register(in: &post)
        Migration_003_TransactionPlaidCategory.register(in: &post)
        Migration_004_ExchangeRates.register(in: &post)
        Migration_005_TransactionCategorySource.register(in: &post)
        Migration_006_ClearReviewOnCategorized.register(in: &post)
        Migration_007_PlaidLinkBalance.register(in: &post)
        Migration_008_TransactionTransferSource.register(in: &post)
        try post.migrate(queue)

        let sources: [String: String?] = try queue.read { db in
            var result: [String: String?] = [:]
            for row in try Row.fetchAll(db, sql: #"SELECT id, transferSource FROM "transaction""#) {
                result[row["id"]] = row["transferSource"]
            }
            return result
        }
        XCTAssertEqual(sources[pairedId], "manual",
                       "pre-provenance pairs must backfill as manual so reconcile can't unlink them")
        XCTAssertEqual(sources[unpairedId] ?? nil, nil)
    }
}

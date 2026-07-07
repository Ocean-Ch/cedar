import XCTest
import GRDB
@testable import Cedar

/// Migration 005's backfill runs once against real user data, so its CASE
/// logic is tested against a database migrated only through 004, seeded, and
/// then migrated forward — the exact upgrade path an existing install takes.
final class Migration005Tests: XCTestCase {

    func test_backfill_stampsProvenanceByImportSource() throws {
        let queue = try DatabaseQueue()

        // Bring the schema to the pre-005 state and seed the three shapes of
        // existing row: hand-entered categorized, Plaid-imported categorized,
        // and uncategorized.
        var pre = DatabaseMigrator()
        Migration_001_InitialSchema.register(in: &pre)
        Migration_002_PlaidSchema.register(in: &pre)
        Migration_003_TransactionPlaidCategory.register(in: &pre)
        Migration_004_ExchangeRates.register(in: &pre)
        try pre.migrate(queue)

        let manualId = UUID().uuidString
        let plaidId = UUID().uuidString
        let uncategorizedId = UUID().uuidString
        try queue.write { db in
            func insert(_ id: String, categoryId: String?, importSource: String?) throws {
                try db.execute(
                    sql: """
                        INSERT INTO "transaction"
                            (id, createdAt, accountId, amount, date, merchant,
                             categoryId, importSource)
                        VALUES (?, ?, ?, '-10', ?, 'Merchant', ?, ?)
                        """,
                    arguments: [id, Date(), UUID().uuidString, Date(), categoryId, importSource])
            }
            try insert(manualId, categoryId: UUID().uuidString, importSource: nil)
            try insert(plaidId, categoryId: UUID().uuidString, importSource: "plaid")
            try insert(uncategorizedId, categoryId: nil, importSource: "plaid")
        }

        var post = DatabaseMigrator()
        Migration_001_InitialSchema.register(in: &post)
        Migration_002_PlaidSchema.register(in: &post)
        Migration_003_TransactionPlaidCategory.register(in: &post)
        Migration_004_ExchangeRates.register(in: &post)
        Migration_005_TransactionCategorySource.register(in: &post)
        try post.migrate(queue)

        let sources: [String: String?] = try queue.read { db in
            var result: [String: String?] = [:]
            for row in try Row.fetchAll(db, sql: #"SELECT id, categorySource FROM "transaction""#) {
                result[row["id"]] = row["categorySource"]
            }
            return result
        }
        XCTAssertEqual(sources[manualId], "manual")
        XCTAssertEqual(sources[plaidId], "plaid")
        XCTAssertEqual(sources[uncategorizedId] ?? nil, nil)
    }
}

import Foundation
import GRDB

/// Owns the GRDB DatabaseQueue, runs migrations, and is the single source of the database connection.
class AppDatabase {
    let queue: DatabaseQueue

    init(queue: DatabaseQueue) throws {
        self.queue = queue
        try Self.migrate(queue)
    }

    /// Creates an in-memory database — used in tests.
    static func makeInMemory() throws -> AppDatabase {
        let queue = try DatabaseQueue()
        return try AppDatabase(queue: queue)
    }

    /// Creates an on-disk database at the given path, creating the enclosing
    /// directory first if it does not exist.
    ///
    /// macOS always has `Library/Application Support`; on iOS it is not created
    /// until something writes there, and `DatabaseQueue(path:)` does not create
    /// missing parents. Without this, the first launch on a phone throws and the
    /// app has no database.
    static func make(atPath path: String) throws -> AppDatabase {
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
        } catch {
            throw AppError.databaseError(error)
        }
        let queue = try DatabaseQueue(path: path)
        return try AppDatabase(queue: queue)
    }

    private static func migrate(_ queue: DatabaseQueue) throws {
        var migrator = DatabaseMigrator()
        Migration_001_InitialSchema.register(in: &migrator)
        Migration_002_PlaidSchema.register(in: &migrator)
        Migration_003_TransactionPlaidCategory.register(in: &migrator)
        Migration_004_ExchangeRates.register(in: &migrator)
        Migration_005_TransactionCategorySource.register(in: &migrator)
        Migration_006_ClearReviewOnCategorized.register(in: &migrator)
        Migration_007_PlaidLinkBalance.register(in: &migrator)
        Migration_008_TransactionTransferSource.register(in: &migrator)
        Migration_009_TransactionOriginalCurrency.register(in: &migrator)
        Migration_010_LocalMidnightDates.register(in: &migrator)
        Migration_011_UpdatedAt.register(in: &migrator)
        Migration_012_InvestmentValues.register(in: &migrator)
        Migration_013_CloudSync.register(in: &migrator)
        try migrator.migrate(queue)
    }
}

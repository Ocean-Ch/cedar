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

    /// Creates an on-disk database at the given path.
    static func make(atPath path: String) throws -> AppDatabase {
        let queue = try DatabaseQueue(path: path)
        return try AppDatabase(queue: queue)
    }

    private static func migrate(_ queue: DatabaseQueue) throws {
        var migrator = DatabaseMigrator()
        Migration_001_InitialSchema.register(in: &migrator)
        Migration_002_SeedSystemCategories.register(in: &migrator)
        Migration_003_NormalizeCategoryIds.register(in: &migrator)
        Migration_004_RenameAccountBalanceColumn.register(in: &migrator)
        Migration_005_AddCategoryKind.register(in: &migrator)
        Migration_006_NormalizeIncomeCategoryIds.register(in: &migrator)
        try migrator.migrate(queue)
    }
}

import GRDB

// Migration 002 seeded the built-in categories with lowercase UUID strings,
// but every Swift-side write goes through `UUID.uuidString` which is always
// uppercase. SQLite text comparison is case-sensitive, so any `fetch(id:)`
// or `delete(id:)` on a seeded category missed its row — surfacing as
// "system categories cannot be deleted" in the UI.
//
// This migration normalizes every category-id-shaped column to uppercase so
// future writes line up with what's on disk. Idempotent: applying UPPER() to
// already-uppercase strings is a no-op.
enum Migration_003_NormalizeCategoryIds {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("003_NormalizeCategoryIds") { db in
            // Order matters: update FK references before changing primary keys
            // so we don't briefly orphan rows. (No FK constraints exist in the
            // schema, but this keeps the data consistent at every step.)
            try db.execute(sql: #"UPDATE "transaction" SET categoryId = UPPER(categoryId) WHERE categoryId IS NOT NULL"#)
            try db.execute(sql: "UPDATE budget SET categoryId = UPPER(categoryId)")
            try db.execute(sql: "UPDATE category SET parentCategoryId = UPPER(parentCategoryId) WHERE parentCategoryId IS NOT NULL")
            try db.execute(sql: "UPDATE category SET id = UPPER(id)")
        }
    }
}

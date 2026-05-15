import GRDB

// Migration_003 normalised every category id to uppercase so Swift-side
// writes (which always go through `UUID.uuidString`, an uppercase string)
// match what's on disk. Migration_005 then seeded a fresh set of income
// categories (Salary, Freelance, Interest, Dividend, Refund) using
// lowercase string literals, silently re-introducing the same case-mismatch
// bug for that specific cohort — transactions tagged with those categories
// could not be joined back to a category row, so they vanished from every
// "spending by category" report on the income side.
//
// Re-runs Migration_003's normalisation so the late-arriving rows snap into
// alignment. Idempotent.
enum Migration_006_NormalizeIncomeCategoryIds {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("006_NormalizeIncomeCategoryIds") { db in
            try db.execute(sql: #"UPDATE "transaction" SET categoryId = UPPER(categoryId) WHERE categoryId IS NOT NULL"#)
            try db.execute(sql: "UPDATE budget SET categoryId = UPPER(categoryId)")
            try db.execute(sql: "UPDATE category SET parentCategoryId = UPPER(parentCategoryId) WHERE parentCategoryId IS NOT NULL")
            try db.execute(sql: "UPDATE category SET id = UPPER(id)")
        }
    }
}

import GRDB

enum Migration_001_InitialSchema {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("001_InitialSchema") { db in
            try db.create(table: "account") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("name", .text).notNull()
                t.column("type", .text).notNull()
                t.column("currency", .text).notNull()
                t.column("openingBalance", .text).notNull().defaults(to: "0")  // Decimal as String
            }

            try db.create(table: "category") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("name", .text).notNull()
                t.column("color", .text).notNull()
                t.column("icon", .text).notNull()
                t.column("parentCategoryId", .text)
                t.column("isSystem", .boolean).notNull().defaults(to: false)
                t.column("kind", .text).notNull().defaults(to: CategoryKind.expense.rawValue)
            }

            try db.create(table: "tag") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("name", .text).notNull()
            }

            try db.create(table: "transaction") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("accountId", .text).notNull()
                t.column("amount", .text).notNull()       // stored as String to preserve Decimal precision
                t.column("date", .datetime).notNull()
                t.column("merchant", .text).notNull()
                t.column("note", .text)
                t.column("categoryId", .text)
                t.column("receiptImagePath", .text)
                t.column("isRecurring", .boolean).notNull().defaults(to: false)
                t.column("recurrenceRule", .text)
                t.column("transferPairId", .text)
                t.column("isPending", .boolean).notNull().defaults(to: false)
            }

            try db.create(table: "transaction_tag") { t in
                t.column("transactionId", .text).notNull()
                t.column("tagId", .text).notNull()
                t.primaryKey(["transactionId", "tagId"])
            }

            try db.create(table: "budget") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("categoryId", .text).notNull()
                t.column("amount", .text).notNull()       // Decimal as String
                t.column("period", .text).notNull()
                t.column("startDate", .datetime).notNull()
                t.column("endDate", .datetime)
                t.column("rollover", .boolean).notNull().defaults(to: false)
                t.column("alertThreshold", .text).notNull().defaults(to: "0.8")  // Decimal as String
            }

            try db.create(table: "rule") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("name", .text).notNull()
                t.column("condition", .text).notNull()    // JSON
                t.column("action", .text).notNull()       // JSON
                t.column("priority", .integer).notNull().defaults(to: 0)
                t.column("isActive", .boolean).notNull().defaults(to: true)
            }

            try db.create(table: "asset") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("name", .text).notNull()
                t.column("type", .text).notNull()
                t.column("purchasePrice", .text)          // Decimal as String, optional
                t.column("purchaseDate", .datetime)
                t.column("currentValue", .text).notNull() // Decimal as String
                t.column("valuationSource", .text).notNull()
                t.column("valuedAt", .datetime).notNull()
                t.column("metadata", .text).notNull().defaults(to: "{}")  // JSON
                t.column("notes", .text)
            }

            try db.create(table: "liability") { t in
                t.column("id", .text).primaryKey()
                t.column("createdAt", .datetime).notNull()
                t.column("name", .text).notNull()
                t.column("type", .text).notNull()
                t.column("originalAmount", .text).notNull()   // Decimal as String
                t.column("currentBalance", .text).notNull()   // Decimal as String
                t.column("interestRate", .text)               // Decimal as String, optional
                t.column("linkedAssetId", .text)
                t.column("linkedAccountId", .text)
                t.column("notes", .text)
            }

            // Seed built-in system categories from the canonical SystemCategories.all
            // list so the install seed and the RestoreSystemCategoriesUseCase path
            // can never drift. UUIDs are written as uppercase via uuidString, matching
            // every Swift-side write.
            for seed in SystemCategories.all {
                try db.execute(
                    sql: """
                        INSERT INTO category (id, createdAt, name, color, icon, parentCategoryId, isSystem, kind)
                        VALUES (?, ?, ?, ?, ?, NULL, 1, ?)
                        """,
                    arguments: [
                        seed.id.uuidString,
                        SystemCategories.seedCreatedAt,
                        seed.name,
                        seed.color,
                        seed.icon,
                        seed.kind.rawValue,
                    ]
                )
            }
        }
    }
}

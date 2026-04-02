import GRDB

enum Migration_001_InitialSchema {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("001_InitialSchema") { db in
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
        }
    }
}

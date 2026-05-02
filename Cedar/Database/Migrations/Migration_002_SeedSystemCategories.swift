import GRDB

enum Migration_002_SeedSystemCategories {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("002_SeedSystemCategories") { db in
            let createdAt = "2024-01-01T00:00:00.000"

            let categories: [(id: String, name: String, icon: String, color: String)] = [
                ("a1000000-0000-0000-0000-000000000001", "Housing",       "house.fill",              "indigo"),
                ("a1000000-0000-0000-0000-000000000002", "Groceries",     "cart.fill",               "green"),
                ("a1000000-0000-0000-0000-000000000003", "Dining Out",    "fork.knife",              "orange"),
                ("a1000000-0000-0000-0000-000000000004", "Transport",     "car.fill",                "blue"),
                ("a1000000-0000-0000-0000-000000000005", "Health",        "cross.fill",              "red"),
                ("a1000000-0000-0000-0000-000000000006", "Entertainment", "tv.fill",                 "purple"),
                ("a1000000-0000-0000-0000-000000000007", "Shopping",      "bag.fill",                "pink"),
                ("a1000000-0000-0000-0000-000000000008", "Personal Care", "sparkles",                "teal"),
                ("a1000000-0000-0000-0000-000000000009", "Travel",        "airplane",                "cyan"),
                ("a1000000-0000-0000-0000-000000000010", "Utilities",     "bolt.fill",               "yellow"),
                ("a1000000-0000-0000-0000-000000000011", "Education",     "book.fill",               "brown"),
                ("a1000000-0000-0000-0000-000000000012", "Savings",       "banknote.fill",           "mint"),
                ("a1000000-0000-0000-0000-000000000013", "Income",        "dollarsign.circle.fill",  "emerald"),
                ("a1000000-0000-0000-0000-000000000014", "Other",         "square.grid.2x2.fill",    "gray"),
            ]

            for category in categories {
                try db.execute(
                    sql: """
                        INSERT INTO category (id, createdAt, name, color, icon, parentCategoryId, isSystem)
                        VALUES (?, ?, ?, ?, ?, NULL, 1)
                        """,
                    arguments: [category.id, createdAt, category.name, category.color, category.icon]
                )
            }
        }
    }
}

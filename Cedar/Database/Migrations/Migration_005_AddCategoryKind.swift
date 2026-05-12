import GRDB

// Adds a `kind` column to `category` so the New Transaction form can filter
// the dropdown by expense vs. income. Existing rows default to "expense";
// the seeded "Income" system category is reclassified to "income"; and a
// handful of additional income system categories are seeded so users have
// reasonable choices the moment they toggle to Income.
enum Migration_005_AddCategoryKind {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("005_AddCategoryKind") { db in
            try db.execute(sql: """
                ALTER TABLE category
                ADD COLUMN kind TEXT NOT NULL DEFAULT 'expense'
                """)

            try db.execute(sql: """
                UPDATE category SET kind = 'income' WHERE name = 'Income'
                """)

            let createdAt = "2024-01-01T00:00:00.000"
            let incomeCategories: [(id: String, name: String, icon: String, color: String)] = [
                ("a1000000-0000-0000-0000-000000000101", "Salary",       "briefcase.fill",          "emerald"),
                ("a1000000-0000-0000-0000-000000000102", "Freelance",    "paintbrush.fill",         "mint"),
                ("a1000000-0000-0000-0000-000000000103", "Interest",     "percent",                 "teal"),
                ("a1000000-0000-0000-0000-000000000104", "Dividend",     "chart.line.uptrend.xyaxis", "cyan"),
                ("a1000000-0000-0000-0000-000000000105", "Refund",       "arrow.uturn.left.circle", "blue"),
            ]
            for category in incomeCategories {
                try db.execute(
                    sql: """
                        INSERT INTO category (id, createdAt, name, color, icon, parentCategoryId, isSystem, kind)
                        VALUES (?, ?, ?, ?, ?, NULL, 1, 'income')
                        """,
                    arguments: [category.id, createdAt, category.name, category.color, category.icon]
                )
            }
        }
    }
}

import GRDB

/// Adds provenance for `categoryId`: which layer set it (`manual`, `rule`,
/// `plaid`, `llm` — see `CategorySource`). Nullable; nil means uncategorized.
///
/// Backfills existing categorized rows best-effort. Rows without an
/// `importSource` were categorized by hand → `manual`. Imported rows are
/// stamped `plaid`: the PFC map set most of them, and `plaid` keeps them
/// re-derivable so rule re-runs can fix the mislabeled backlog. (A hand-set
/// category on an imported row predating this column is stamped `plaid` too —
/// acceptable, since re-derivation only happens when the user explicitly
/// opts into re-applying over auto-categorized rows.)
enum Migration_005_TransactionCategorySource {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("005_TransactionCategorySource") { db in
            try db.alter(table: "transaction") { t in
                t.add(column: "categorySource", .text)
            }
            try db.execute(sql: """
                UPDATE "transaction"
                SET categorySource = CASE
                    WHEN importSource IS NULL THEN 'manual'
                    ELSE 'plaid'
                END
                WHERE categoryId IS NOT NULL
                """)
        }
    }
}

import GRDB

/// The review model changed from "confirm every auto-categorization" to
/// "surface only uncategorized transactions": deterministic layers (rules,
/// Plaid map) are trusted, and `needsReview` now means "uncategorized and not
/// yet seen by the user".
///
/// Categorized rows flagged under the old model (the never-confirmed
/// "suggested" backlog) would otherwise be stranded — nothing clears them
/// anymore. Un-flag them; uncategorized rows keep their flag and surface as
/// "new" in the review UI.
enum Migration_006_ClearReviewOnCategorized {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("006_ClearReviewOnCategorized") { db in
            try db.execute(sql: """
                UPDATE "transaction"
                SET needsReview = 0
                WHERE categoryId IS NOT NULL AND needsReview = 1
                """)
        }
    }
}

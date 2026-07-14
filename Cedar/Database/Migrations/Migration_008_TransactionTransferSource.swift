import GRDB

/// Adds provenance for `transferPairId`: whether the pair was made by the
/// automatic matcher (`auto`) or deliberately by the user (`manual` — see
/// `TransferSource`). Before this column, `reconcileTransferPairs` had to
/// guess manual pairs from their shape (unequal magnitude, a non-Plaid leg)
/// and silently unlinked manual pairs of two equal-magnitude Plaid legs —
/// exactly the wires/P2P/misclassified transfers users pair by hand.
///
/// Backfills every currently paired row as `manual`: provenance can't be
/// recovered, and the failure modes are asymmetric. A stale auto pair kept
/// alive is visible in the ledger and one unmark away from fixed; a manual
/// pair silently unlinked corrupts spending/income reports with no trace.
/// Orphan cleanup (a pair reduced to one leg) still applies to every pair
/// regardless of source.
enum Migration_008_TransactionTransferSource {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("008_TransactionTransferSource") { db in
            try db.alter(table: "transaction") { t in
                t.add(column: "transferSource", .text)
            }
            try db.execute(sql: """
                UPDATE "transaction"
                SET transferSource = 'manual'
                WHERE transferPairId IS NOT NULL
                """)
        }
    }
}

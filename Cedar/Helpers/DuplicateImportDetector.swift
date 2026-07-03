import Foundation

// MARK: - DuplicateImportGroup
// One set of Plaid rows Cedar imported for the same underlying transaction:
// the copy to keep (newest) plus older copies safe to remove.

struct DuplicateImportGroup {
    let kept: Transaction
    let removals: [Transaction]
}

// MARK: - DuplicateImportDetector
// Finds cross-sync duplicate Plaid imports — the same bank transaction pulled
// in more than once under different `plaidTransactionId`s (pending → posted, or
// descriptor/category re-enrichment), which double-counts in balances. The sync
// engine now prevents new ones; this cleans up the backlog.
//
// Conservative by construction:
// • Only `plaid`-sourced rows are considered.
// • A group must share account + calendar day + exact amount AND have been
//   imported across ≥2 different sync days (distinct `createdAt` days), so two
//   genuinely-separate same-amount charges from a single sync are never touched.
// • The newest copy is kept; only *unedited* older copies (still `needsReview`,
//   no category) are eligible for removal, so a categorized row is never lost.
//
// Pure and stateless — lives in Helpers/ so the find use case can share it and
// the logic is unit-testable without a database.

enum DuplicateImportDetector {

    static func duplicates(
        in transactions: [Transaction],
        calendar: Calendar = .current
    ) -> [DuplicateImportGroup] {
        struct Key: Hashable {
            let account: UUID
            let day: Date
            let amount: Decimal
        }

        let plaid = transactions.filter { $0.importSource == "plaid" }
        let grouped = Dictionary(grouping: plaid) { txn in
            Key(account: txn.accountId,
                day: calendar.startOfDay(for: txn.date),
                amount: txn.amount)
        }

        var result: [DuplicateImportGroup] = []
        for (_, rows) in grouped where rows.count >= 2 {
            // Re-imported across ≥2 syncs? A single sync emitting two equal-amount
            // rows is almost always two real charges — leave those alone.
            let syncDays = Set(rows.map { calendar.startOfDay(for: $0.createdAt) })
            guard syncDays.count >= 2 else { continue }

            let newestFirst = rows.sorted { $0.createdAt > $1.createdAt }
            let kept = newestFirst[0]
            let removals = newestFirst.dropFirst().filter {
                $0.needsReview && $0.categoryId == nil
            }
            guard !removals.isEmpty else { continue }
            result.append(DuplicateImportGroup(kept: kept, removals: Array(removals)))
        }
        // Newest transaction first for a stable, readable review list.
        return result.sorted { $0.kept.date > $1.kept.date }
    }
}

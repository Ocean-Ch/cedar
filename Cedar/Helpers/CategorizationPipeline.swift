import Foundation

/// The layered auto-categorization order for incoming transactions:
/// L1 user rules → L2 Plaid PFC map. Each layer only fills a still-nil
/// `categoryId`; the pipeline stamps `categorySource` and owns the review
/// flag for rows it sees:
///
///   • L1 match  → `categorySource = .rule`,  `needsReview = false` — a rule
///     is the user's stated intent, so its output is trusted.
///   • L2 match  → `categorySource = .plaid`, `needsReview = true` — a
///     built-in suggestion the user confirms in review.
///   • no match  → uncategorized, `needsReview = true` — the manual-review
///     backlog.
///
/// Callers (`PlaidSyncEngine`, `ImportTransactionsUseCase`,
/// `SuggestCategoriesUseCase`) share this instead of hand-rolling the order.
/// The on-device LLM layer (L3) is deliberately *not* here: it is async and
/// availability-gated, and runs as a separate background pass over whatever
/// this pipeline leaves uncategorized.
enum CategorizationPipeline {

    /// Runs the pipeline over one transaction. `validCategoryIds` is the live
    /// category set — both layers refuse to assign a category that no longer
    /// exists, so a deleted category degrades to "no suggestion", never a
    /// dangling id. Returns the updated transaction plus tag ids accumulated
    /// by rule `addTag` actions (the caller persists both).
    ///
    /// A transaction that arrives already categorized passes through with its
    /// category, source, and review flag untouched — rules may still rename
    /// the merchant or add tags.
    static func run(
        _ transaction: Transaction,
        rules: [Rule],
        validCategoryIds: Set<UUID>
    ) -> (transaction: Transaction, tagIdsToAdd: [UUID]) {
        let arrivedCategorized = transaction.categoryId != nil
        var (result, tagIds) = RuleEngine.apply(rules, to: transaction, validCategoryIds: validCategoryIds)
        guard !arrivedCategorized else { return (result, tagIds) }

        if result.categoryId != nil {
            result.categorySource = .rule
            result.needsReview = false
        } else if let mapped = PlaidCategoryMapper.cedarCategoryId(forPlaidDetailed: result.plaidCategory),
                  validCategoryIds.contains(mapped) {
            result.categoryId = mapped
            result.categorySource = .plaid
            result.needsReview = true
        } else {
            result.needsReview = true
        }
        return (result, tagIds)
    }
}

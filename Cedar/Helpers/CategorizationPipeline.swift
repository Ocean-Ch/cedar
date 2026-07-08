import Foundation

/// The layered auto-categorization order for incoming transactions:
/// L1 user rules → L2 Plaid PFC map. Each layer only fills a still-nil
/// `categoryId`; the pipeline stamps `categorySource`. Both deterministic
/// layers are trusted — their output applies silently, and a wrong guess is
/// simply recategorized wherever the user notices it (or fixed for good with
/// a rule).
///
/// `needsReview` means "uncategorized and the user hasn't seen it yet":
///
///   • any categorization (L1 or L2) → `needsReview = false` — the row no
///     longer needs the user's attention.
///   • no match → `needsReview` is left exactly as it arrived. New imports
///     arrive flagged `true` (unseen); a backfill pass over a row the user
///     already marked as seen must not flip it back to unseen.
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
            result.needsReview = false
        }
        return (result, tagIds)
    }
}

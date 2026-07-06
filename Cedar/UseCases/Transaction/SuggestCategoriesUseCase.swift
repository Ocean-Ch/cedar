import Foundation

/// Repeatable auto-categorization pass over the review backlog. Applies the
/// deterministic `PlaidCategoryMapper` to transactions that still need review
/// and have no category yet, guarded against the live category set.
///
/// Idempotent by construction: it only scans `needsReview && uncategorized`
/// rows and only ever *fills* a `nil` `categoryId`, so re-running never
/// disturbs a categorized or already-reviewed row, and the existence guard
/// means it never writes an id for a category the user has deleted. Safe to run
/// after every sync.
///
/// This complements the inline pass in `PlaidSyncEngine` (which categorizes
/// rows as they arrive): this catches the pre-existing backlog and anything a
/// later map improvement now covers. It's also the seam the on-device LLM layer
/// and the manual review screen build on.
struct SuggestCategoriesUseCase {

    struct Output: Equatable {
        /// Rows in the review backlog that were considered.
        var scanned: Int
        /// Rows the map placed into a category this run.
        var categorized: Int
    }

    private let transactions: TransactionRepositoryProtocol
    private let categories: CategoryRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol, categories: CategoryRepositoryProtocol) {
        self.transactions = transactions
        self.categories = categories
    }

    @discardableResult
    func execute() throws -> Output {
        let existingCategoryIds = Set(try categories.fetchAll().map(\.id))
        let candidates = try transactions.fetchAll(
            filter: TransactionFilter(needsReview: true, isUncategorized: true))

        var categorized = 0
        for var transaction in candidates {
            guard
                let mapped = PlaidCategoryMapper.cedarCategoryId(forPlaidDetailed: transaction.plaidCategory),
                existingCategoryIds.contains(mapped)
            else { continue }
            transaction.categoryId = mapped
            try transactions.save(transaction)
            categorized += 1
        }
        return Output(scanned: candidates.count, categorized: categorized)
    }
}

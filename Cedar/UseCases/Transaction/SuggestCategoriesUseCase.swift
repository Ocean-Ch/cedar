import Foundation

/// Repeatable auto-categorization pass over existing transactions. Runs the
/// full `CategorizationPipeline` (user rules, then the Plaid map), so a newly
/// created rule takes effect on the backlog, not just on future imports.
///
/// Two scopes:
///   • `.backlog` (the default, run after every sync) — every uncategorized
///     row, seen or not (a new rule should place a transaction the user
///     parked as "seen" too; the pipeline preserves the seen flag on
///     no-match). Idempotent: it only ever *fills* a nil `categoryId`, so
///     re-running never disturbs a categorized row.
///   • `.reapplyToAutoCategorized` (the rule editor's "re-apply" affordance) —
///     the backlog *plus* rows whose category was set by an auto layer
///     (`rule` / `plaid` / `llm`), which are re-derived from scratch so a new
///     or edited rule can correct earlier automatic output. Rows the user
///     categorized (`manual`) are never touched, in any scope.
///
/// Transfer legs are skipped everywhere — a transfer is not spending.
struct SuggestCategoriesUseCase {

    enum Scope {
        case backlog
        case reapplyToAutoCategorized
    }

    struct Output: Equatable {
        /// Rows considered.
        var scanned: Int
        /// Previously uncategorized rows that got a category this run.
        var categorized: Int
        /// Auto-categorized rows whose category changed this run
        /// (only ever non-zero for `.reapplyToAutoCategorized`).
        var recategorized: Int
    }

    private let transactions: TransactionRepositoryProtocol
    private let categories: CategoryRepositoryProtocol
    private let rules: RuleRepositoryProtocol
    private let tags: TagRepositoryProtocol
    private let accounts: AccountRepositoryProtocol

    init(
        transactions: TransactionRepositoryProtocol,
        categories: CategoryRepositoryProtocol,
        rules: RuleRepositoryProtocol,
        tags: TagRepositoryProtocol,
        accounts: AccountRepositoryProtocol
    ) {
        self.transactions = transactions
        self.categories = categories
        self.rules = rules
        self.tags = tags
        self.accounts = accounts
    }

    @discardableResult
    func execute(scope: Scope = .backlog) throws -> Output {
        let categoriesById = Dictionary(uniqueKeysWithValues:
            try categories.fetchAll().map { ($0.id, $0) })
        let accountTypesById = Dictionary(uniqueKeysWithValues:
            try accounts.fetchAll().map { ($0.id, $0.type) })
        let activeRules = try rules.fetchActive()

        var candidates = try transactions.fetchAll(
            filter: TransactionFilter(isUncategorized: true))
        if scope == .reapplyToAutoCategorized {
            let auto = try transactions.fetchAll(filter: TransactionFilter(isUncategorized: false))
                .filter { $0.categorySource != nil && $0.categorySource != .manual }
            candidates += auto
        }
        candidates.removeAll { $0.transferPairId != nil }

        var output = Output(scanned: candidates.count, categorized: 0, recategorized: 0)
        for original in candidates {
            // Strip auto-derived output so the pipeline re-derives from
            // scratch — cheapest layer wins again. (Backlog rows are already
            // uncategorized; this only bites in the re-apply scope.)
            var seed = original
            if seed.categorySource != nil, seed.categorySource != .manual {
                seed.categoryId = nil
                seed.categorySource = nil
            }
            let (result, tagIdsToAdd) = CategorizationPipeline.run(
                seed, rules: activeRules,
                categoriesById: categoriesById, accountTypesById: accountTypesById)

            if result != original {
                try transactions.save(result)
            }
            if !tagIdsToAdd.isEmpty {
                // setTags replaces the full list — merge with what's there.
                let existing = try tags.fetchTags(for: original.id).map(\.id)
                let merged = existing + tagIdsToAdd.filter { !existing.contains($0) }
                if merged != existing {
                    try tags.setTags(merged, for: original.id)
                }
            }

            if original.categoryId == nil, result.categoryId != nil {
                output.categorized += 1
            } else if let before = original.categoryId, result.categoryId != before {
                output.recategorized += 1
            }
        }
        return output
    }
}

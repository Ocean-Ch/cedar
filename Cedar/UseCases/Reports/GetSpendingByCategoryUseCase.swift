import Foundation

/// Returns spending totals grouped by category for a given date interval.
/// Totals are net (see `CategoryNet`): a refund filed under a category takes
/// money back off it, and a category whose refunds cover its spending drops
/// out of the result.
struct GetSpendingByCategoryUseCase {

    struct CategorySpending {
        var category: Category
        /// Total spend for the category, converted into the display currency —
        /// so ring proportions and percentages compare on one scale even when
        /// the underlying transactions span currencies.
        var amount: Decimal
        var percentOfTotal: Decimal
        /// Per-currency composition of `amount` (net of refunds), for callers
        /// that render the total per currency instead of converted.
        var breakdown: MoneyBreakdown
    }

    struct Input {
        var interval: DateInterval
        var includeSubcategories: Bool
        /// Which kind of category to total. `.expense` → money out, less
        /// refunds; `.income` → money in, less reversals. Defaults to
        /// `.expense` to preserve every pre-existing call site's contract.
        var kind: CategoryKind = .expense
    }

    private let transactions: TransactionRepositoryProtocol
    private let categories: CategoryRepositoryProtocol
    private let accounts: AccountRepositoryProtocol

    init(
        transactions: TransactionRepositoryProtocol,
        categories: CategoryRepositoryProtocol,
        accounts: AccountRepositoryProtocol
    ) {
        self.transactions = transactions
        self.categories = categories
        self.accounts = accounts
    }

    func execute(_ input: Input) throws -> [CategorySpending] {
        let allTransactions = try transactions.fetchAll(filter: TransactionFilter(interval: input.interval))

        // Each transaction's contribution is accumulated in its account's
        // currency, so totals aren't summed across currencies as if they were
        // one unit. Both directions count — a refund offsets the spending it
        // undoes (`CategoryNet`); the kind check below keeps each row in its
        // own category's distribution.
        let display = AppPreferences.displayCurrencyCode
        let converter = CurrencyConverter.shared
        let currencyByAccount = Dictionary(
            try accounts.fetchAll().map { ($0.id, $0.currency) },
            uniquingKeysWith: { first, _ in first }
        )

        var breakdowns: [UUID: MoneyBreakdown] = [:]
        for t in allTransactions {
            guard let categoryId = t.categoryId,
                  let contribution = CategoryNet.contribution(of: t, kind: input.kind)
            else { continue }
            breakdowns[categoryId, default: MoneyBreakdown()]
                .add(contribution, currencyByAccount[t.accountId] ?? display)
        }

        // Only categories of the requested kind with something left after
        // refunds take part — a fully refunded category neither shows nor
        // dilutes the others' percentages.
        var kinds: [UUID: Category] = [:]
        for categoryId in breakdowns.keys {
            if let category = try categories.fetch(id: categoryId), category.kind == input.kind {
                kinds[categoryId] = category
            }
        }
        breakdowns = breakdowns.filter { kinds[$0.key] != nil }

        // Converted totals drive the ring proportions + percentages so mixed
        // currencies compare on one scale; the breakdown keeps the per-currency
        // detail for callers that want it.
        let converted = breakdowns
            .mapValues { $0.total(in: display, using: converter) }
            .filter { $0.value > 0 }
        let grandTotal = converted.values.reduce(Decimal.zero, +)
        guard grandTotal > 0 else { return [] }

        var results: [CategorySpending] = []
        for (categoryId, breakdown) in breakdowns {
            guard let category = kinds[categoryId], let amount = converted[categoryId] else { continue }
            if !input.includeSubcategories && category.parentCategoryId != nil { continue }
            let percent = grandTotal > 0 ? amount / grandTotal : 0
            results.append(CategorySpending(
                category: category, amount: amount, percentOfTotal: percent, breakdown: breakdown
            ))
        }
        return results.sorted { $0.amount > $1.amount }
    }
}

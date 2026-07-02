import Foundation

/// Returns spending totals grouped by category for a given date interval.
struct GetSpendingByCategoryUseCase {

    struct CategorySpending {
        var category: Category
        /// Total spend for the category, converted into the display currency —
        /// so ring proportions and percentages compare on one scale even when
        /// the underlying transactions span currencies.
        var amount: Decimal
        var percentOfTotal: Decimal
        /// Per-currency composition of `amount` (magnitudes), for callers that
        /// render the total per currency instead of converted.
        var breakdown: MoneyBreakdown
    }

    struct Input {
        var interval: DateInterval
        var includeSubcategories: Bool
        /// Which side of the ledger to aggregate. `.expense` → negative amounts,
        /// `.income` → positive amounts. Defaults to `.expense` to preserve
        /// every pre-existing call site's contract.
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
        let filtered: [Transaction]
        switch input.kind {
        case .expense:
            filtered = allTransactions.filter { $0.amount < 0 && $0.transferPairId == nil }
        case .income:
            filtered = allTransactions.filter { $0.amount > 0 && $0.transferPairId == nil }
        }

        // Each transaction's magnitude is accumulated in its account's currency,
        // so totals aren't summed across currencies as if they were one unit.
        let display = AppPreferences.displayCurrencyCode
        let converter = CurrencyConverter.shared
        let currencyByAccount = Dictionary(
            try accounts.fetchAll().map { ($0.id, $0.currency) },
            uniquingKeysWith: { first, _ in first }
        )

        var breakdowns: [UUID: MoneyBreakdown] = [:]
        for t in filtered {
            guard let categoryId = t.categoryId else { continue }
            breakdowns[categoryId, default: MoneyBreakdown()]
                .add(abs(t.amount), currencyByAccount[t.accountId] ?? display)
        }

        // Converted totals drive the ring proportions + percentages so mixed
        // currencies compare on one scale; the breakdown keeps the per-currency
        // detail for callers that want it.
        let converted = breakdowns.mapValues { $0.total(in: display, using: converter) }
        let grandTotal = converted.values.reduce(Decimal.zero, +)
        guard grandTotal > 0 else { return [] }

        var results: [CategorySpending] = []
        for (categoryId, breakdown) in breakdowns {
            guard let category = try categories.fetch(id: categoryId) else { continue }
            if !input.includeSubcategories && category.parentCategoryId != nil { continue }
            // Drop rows whose category kind doesn't match the requested kind —
            // protects against income posted under an expense category (or vice
            // versa) showing up in the wrong distribution.
            if category.kind != input.kind { continue }
            let amount = converted[categoryId] ?? 0
            let percent = grandTotal > 0 ? amount / grandTotal : 0
            results.append(CategorySpending(
                category: category, amount: amount, percentOfTotal: percent, breakdown: breakdown
            ))
        }
        return results.sorted { $0.amount > $1.amount }
    }
}

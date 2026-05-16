import Foundation

/// Returns spending totals grouped by category for a given date interval.
struct GetSpendingByCategoryUseCase {

    struct CategorySpending {
        var category: Category
        var amount: Decimal
        var percentOfTotal: Decimal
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

    init(transactions: TransactionRepositoryProtocol, categories: CategoryRepositoryProtocol) {
        self.transactions = transactions
        self.categories = categories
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

        var totals: [UUID: Decimal] = [:]
        for t in filtered {
            guard let categoryId = t.categoryId else { continue }
            totals[categoryId, default: 0] += abs(t.amount)
        }

        let grandTotal = totals.values.reduce(Decimal.zero, +)
        guard grandTotal > 0 else { return [] }

        var results: [CategorySpending] = []
        for (categoryId, amount) in totals {
            guard let category = try categories.fetch(id: categoryId) else { continue }
            if !input.includeSubcategories && category.parentCategoryId != nil { continue }
            // Drop rows whose category kind doesn't match the requested kind —
            // protects against income posted under an expense category (or vice
            // versa) showing up in the wrong distribution.
            if category.kind != input.kind { continue }
            let percent = grandTotal > 0 ? amount / grandTotal : 0
            results.append(CategorySpending(category: category, amount: amount, percentOfTotal: percent))
        }
        return results.sorted { $0.amount > $1.amount }
    }
}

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
    }

    private let transactions: TransactionRepositoryProtocol
    private let categories: CategoryRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol, categories: CategoryRepositoryProtocol) {
        self.transactions = transactions
        self.categories = categories
    }

    func execute(_ input: Input) throws -> [CategorySpending] {
        let allTransactions = try transactions.fetchAll(filter: TransactionFilter(interval: input.interval))
        let expenses = allTransactions.filter { $0.amount < 0 && $0.transferPairId == nil }

        var totals: [UUID: Decimal] = [:]
        for t in expenses {
            guard let categoryId = t.categoryId else { continue }
            totals[categoryId, default: 0] += abs(t.amount)
        }

        let grandTotal = totals.values.reduce(Decimal.zero, +)
        guard grandTotal > 0 else { return [] }

        var results: [CategorySpending] = []
        for (categoryId, amount) in totals {
            guard let category = try categories.fetch(id: categoryId) else { continue }
            if !input.includeSubcategories && category.parentCategoryId != nil { continue }
            let percent = grandTotal > 0 ? amount / grandTotal : 0
            results.append(CategorySpending(category: category, amount: amount, percentOfTotal: percent))
        }
        return results.sorted { $0.amount > $1.amount }
    }
}

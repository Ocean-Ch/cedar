import SwiftUI

// MARK: - CategoryTransactionsViewModel
// Backs the drill-in sheet opened by tapping a card on the Categories grid:
// every transaction assigned to one category, newest first (repository
// default order), with a per-currency net total for the header.

@Observable
final class CategoryTransactionsViewModel {

    // MARK: - State

    let category: Category
    var transactions: [Transaction] = []
    var accountMap: [UUID: Account] = [:]
    var errorMessage: String? = nil

    // MARK: - Use Cases

    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getAccountsUseCase: GetAccountsUseCase

    // MARK: - Init

    init(container: DependencyContainer, category: Category) {
        self.category = category
        self.getTransactionsUseCase = container.getTransactions
        self.getAccountsUseCase = container.getAccounts
    }

    // MARK: - Header summary

    /// Net across every listed transaction, accumulated per currency — a
    /// refund in an expense category (or a reversal in an income one) offsets
    /// the figure rather than inflating it.
    var netTotalFormatted: String {
        let breakdown = MoneyBreakdown.from(
            transactions,
            currencyByAccount: accountMap.mapValues(\.currency)
        ) { $0.amount }
        return MoneyFormat.aggregate(breakdown)
    }

    var countLabel: String {
        transactions.count == 1 ? "1 transaction" : "\(transactions.count) transactions"
    }

    // MARK: - Load

    @MainActor
    func load() {
        errorMessage = nil
        do {
            transactions = try getTransactionsUseCase.execute(
                filter: TransactionFilter(categoryId: category.id)
            )
            let accounts = try getAccountsUseCase.execute()
            accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Preview support

extension CategoryTransactionsViewModel {
    static var preview: CategoryTransactionsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let category = Category(
            id: UUID(), createdAt: Date(), name: "Food & Dining",
            color: "#77574d", icon: "fork.knife", parentCategoryId: nil,
            isSystem: false, kind: .expense
        )
        let vm = CategoryTransactionsViewModel(container: container, category: category)

        let now = Date()
        let calendar = Calendar.current
        vm.transactions = [
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: -42.80,
                date: calendar.date(byAdding: .day, value: -1, to: now)!,
                merchant: "Hudson Coffee Roasters", note: nil, categoryId: category.id,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: -124.50,
                date: calendar.date(byAdding: .day, value: -4, to: now)!,
                merchant: "Cedar Grove Market", note: nil, categoryId: category.id,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
        ]
        return vm
    }
}

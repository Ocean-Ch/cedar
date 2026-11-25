import SwiftUI

// MARK: - CategoryTransactionsViewModel
// Backs the drill-in sheet opened by tapping a category — a Categories card,
// a dashboard Top Categories row, or a budget: the transactions assigned to
// it, newest first (repository default order), with a per-currency net total
// for the header. Opens on the period the user was looking at (the month on
// the Categories screen, a budget's current period) so the list adds up to
// the figure they tapped; one toggle widens it to all time. Rows can be
// evicted from the category in place (with a brief undo window); everything
// else about a transaction is still edited on the Transactions screen.

@Observable
final class CategoryTransactionsViewModel {

    /// The most recent eviction, kept just long enough to offer an undo.
    /// Restoring re-inserts at the original position so the list doesn't
    /// reshuffle under the user.
    struct PendingRemoval: Equatable {
        let transaction: Transaction
        let index: Int

        static func == (lhs: PendingRemoval, rhs: PendingRemoval) -> Bool {
            lhs.transaction.id == rhs.transaction.id
        }
    }

    // MARK: - State

    let category: Category
    /// The period the sheet opened on, and its label ("November 2026"). Nil
    /// when opened without one — then it only ever shows all time.
    let period: DateInterval?
    let periodLabel: String?
    /// Off: just `period`. On: every transaction in the category.
    /// The view reloads when this flips.
    var showsAllTime: Bool = false
    var transactions: [Transaction] = []
    var accountMap: [UUID: Account] = [:]
    var errorMessage: String? = nil
    var pendingRemoval: PendingRemoval? = nil

    // MARK: - Use Cases

    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let updateTransactionUseCase: UpdateTransactionUseCase

    // MARK: - Init

    init(
        container: DependencyContainer,
        category: Category,
        period: DateInterval? = nil,
        periodLabel: String? = nil
    ) {
        self.category = category
        self.period = period
        self.periodLabel = periodLabel
        self.getTransactionsUseCase = container.getTransactions
        self.getAccountsUseCase = container.getAccounts
        self.updateTransactionUseCase = container.updateTransaction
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

    var emptyMessage: String {
        if !showsAllTime, let periodLabel {
            return "Nothing in \(category.name) in \(periodLabel)."
        }
        return "No transactions in this category yet."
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
                filter: TransactionFilter(
                    categoryId: category.id,
                    interval: showsAllTime ? nil : period
                )
            )
            let accounts = try getAccountsUseCase.execute()
            accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Remove / undo

    /// Clears the transaction's category (it re-enters the review queue, same
    /// as delete-category orphans) and drops it from the list, remembering it
    /// for one undo.
    @MainActor
    func removeFromCategory(_ transaction: Transaction) {
        do {
            _ = try updateTransactionUseCase.execute(
                .init(id: transaction.id, clearCategory: true)
            )
            guard let index = transactions.firstIndex(where: { $0.id == transaction.id }) else { return }
            pendingRemoval = PendingRemoval(transaction: transactions.remove(at: index), index: index)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-assigns the category and puts the row back where it was. The restored
    /// assignment is recorded as manual — the user just vouched for it.
    @MainActor
    func undoRemoval() {
        guard let pending = pendingRemoval else { return }
        do {
            _ = try updateTransactionUseCase.execute(
                .init(id: pending.transaction.id, categoryId: category.id)
            )
            transactions.insert(pending.transaction, at: min(pending.index, transactions.count))
            pendingRemoval = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    func dismissRemovalNotice() {
        pendingRemoval = nil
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

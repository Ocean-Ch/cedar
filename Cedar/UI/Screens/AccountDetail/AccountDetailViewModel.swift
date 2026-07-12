import SwiftUI

// MARK: - AccountDetailViewModel
// Backs the per-account ledger screen: every transaction on one account,
// scoped by a segment (all / spending & income / transfers), with the same
// row actions the Transactions screen offers (edit, delete, unmark transfer).

@Observable
final class AccountDetailViewModel {

    // MARK: - Scope

    /// Which slice of the account's ledger is on screen. `regular` is real
    /// spending/income (unpaired rows); `transfers` is the paired legs of
    /// internal moves between the user's own accounts.
    enum Scope: Hashable {
        case all, regular, transfers
    }

    // MARK: - State

    let account: Account
    /// Live balance for the header. Seeded from the Accounts screen's map so
    /// the push renders instantly; refreshed on every `load()`.
    var liveBalance: Decimal
    var categoryMap: [UUID: Category] = [:]
    var accountMap: [UUID: Account] = [:]
    var scope: Scope = .all { didSet { resetPagination() } }
    var isLoading = false
    var errorMessage: String? = nil

    /// Every transaction on this account, repo order (newest first).
    private(set) var accountTransactions: [Transaction] = []
    /// Whole-ledger set, kept so transfer popovers can resolve counter-legs
    /// that live in *other* accounts.
    private var allTransactions: [Transaction] = []

    // MARK: - Scope filtering

    var allCount: Int { accountTransactions.count }
    var transferCount: Int { accountTransactions.count { $0.transferPairId != nil } }
    var regularCount: Int { allCount - transferCount }

    /// The account's rows narrowed to the active scope — pagination reads
    /// from this, so counts and "Showing X of Y" always agree with the pills.
    var scopedTransactions: [Transaction] {
        switch scope {
        case .all:       accountTransactions
        case .regular:   accountTransactions.filter { $0.transferPairId == nil }
        case .transfers: accountTransactions.filter { $0.transferPairId != nil }
        }
    }

    // MARK: - Pagination

    private let pageSize = 20
    var loadedCount = 20

    var displayedTransactions: [Transaction] {
        Array(scopedTransactions.prefix(loadedCount))
    }

    var hasMore: Bool { loadedCount < scopedTransactions.count }
    var totalCount: Int { scopedTransactions.count }

    // MARK: - Use Cases

    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let getAccountBalanceUseCase: GetAccountBalanceUseCase
    private let deleteTransactionUseCase: DeleteTransactionUseCase
    private let unmarkTransferUseCase: UnmarkTransferUseCase
    /// Held so a row can spin up the shared transaction editor
    /// (`NewTransactionViewModel`), matching the Transactions screen.
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer, account: Account, liveBalance: Decimal) {
        self.container = container
        self.account = account
        self.liveBalance = liveBalance
        self.getTransactionsUseCase = container.getTransactions
        self.getCategoriesUseCase = container.getCategories
        self.getAccountsUseCase = container.getAccounts
        self.getAccountBalanceUseCase = container.getAccountBalance
        self.deleteTransactionUseCase = container.deleteTransaction
        self.unmarkTransferUseCase = container.unmarkTransfer
    }

    // MARK: - Row actions

    func makeEditViewModel(for transaction: Transaction) -> NewTransactionViewModel {
        NewTransactionViewModel(container: container, editing: transaction)
    }

    /// Counter-leg(s) of `source`'s transfer for the badge popover. Resolved
    /// against the whole ledger — the partner leg lives in another account.
    func pairedLegs(for source: Transaction) -> [TransferLegDisplay] {
        TransferLegDisplay.legs(for: source, among: allTransactions, accountMap: accountMap)
    }

    /// Deletes a transaction (both legs, when it's a transfer — see
    /// `DeleteTransactionUseCase`) and reloads.
    @MainActor
    func deleteTransaction(_ id: UUID) {
        do {
            try deleteTransactionUseCase.execute(.init(id: id))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Splits a transfer back into ordinary spending/income and reloads so
    /// the scope counts and list reflect the change.
    @MainActor
    func unmarkTransfer(_ id: UUID) {
        do {
            try unmarkTransferUseCase.execute(.init(id: id))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Load

    @MainActor
    func load() {
        isLoading = true
        errorMessage = nil
        do {
            allTransactions = try getTransactionsUseCase.execute(filter: TransactionFilter())
            accountTransactions = allTransactions.filter { $0.accountId == account.id }
            liveBalance = try getAccountBalanceUseCase.execute(.init(id: account.id))
            let cats = try getCategoriesUseCase.execute(.init(includeSystem: true, parentId: nil))
            categoryMap = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, $0) })
            let accs = try getAccountsUseCase.execute()
            accountMap = Dictionary(uniqueKeysWithValues: accs.map { ($0.id, $0) })
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    @MainActor
    func loadMore() {
        loadedCount += pageSize
    }

    private func resetPagination() {
        loadedCount = pageSize
    }
}

// MARK: - Preview support

extension AccountDetailViewModel {
    @MainActor
    static var preview: AccountDetailViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let account = Account(
            id: UUID(), createdAt: .now, name: "Premier Checking",
            type: .chequing, currency: "USD", openingBalance: 42850
        )
        let vm = AccountDetailViewModel(container: container, account: account, liveBalance: 42850)

        let now = Date()
        let calendar = Calendar.current
        let pairId = UUID()
        vm.accountTransactions = [
            Transaction(
                id: UUID(), createdAt: now, accountId: account.id, amount: -124.50,
                date: calendar.date(byAdding: .day, value: -1, to: now)!,
                merchant: "Artisan Botany Supplies", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: account.id, amount: 3204.00,
                date: calendar.date(byAdding: .day, value: -3, to: now)!,
                merchant: "Dividend Payment: CEDR", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: account.id, amount: -5000,
                date: calendar.date(byAdding: .day, value: -5, to: now)!,
                merchant: "Transfer to High-Yield Reserve", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: pairId, isPending: false
            ),
        ]
        vm.accountMap = [account.id: account]
        return vm
    }
}

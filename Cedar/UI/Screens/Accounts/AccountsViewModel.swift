import SwiftUI

// MARK: - AccountsViewModel

@Observable
final class AccountsViewModel {

    // MARK: - State

    var accounts: [Account] = []
    var transfers: [Transaction] = []
    var accountMap: [UUID: Account] = [:]
    var balanceMap: [UUID: Decimal] = [:]
    var transactionCountMap: [UUID: Int] = [:]
    var isLoading = false
    var errorMessage: String? = nil

    var hasAccounts: Bool {
        !accounts.isEmpty
    }

    // MARK: - Use Cases

    private let getAccountsUseCase: GetAccountsUseCase
    private let getAccountBalanceUseCase: GetAccountBalanceUseCase
    private let getTransactionsUseCase: GetTransactionsUseCase
    private let updateAccountUseCase: UpdateAccountUseCase
    private let deleteAccountUseCase: DeleteAccountUseCase

    // MARK: - Init

    init(container: DependencyContainer) {
        self.getAccountsUseCase = container.getAccounts
        self.getAccountBalanceUseCase = container.getAccountBalance
        self.getTransactionsUseCase = container.getTransactions
        self.updateAccountUseCase = container.updateAccount
        self.deleteAccountUseCase = container.deleteAccount
    }

    // MARK: - Edit / Delete

    func makeEditViewModel(for account: Account) -> EditAccountViewModel {
        EditAccountViewModel(
            account: account,
            liveBalance: balanceMap[account.id] ?? account.openingBalance,
            updateAccountUseCase: updateAccountUseCase
        )
    }

    @MainActor
    func deleteAccount(_ id: UUID) {
        do {
            try deleteAccountUseCase.execute(.init(id: id))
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
            try loadAccounts()
            try loadTransactionsAndBalances()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Private helpers

    @MainActor
    private func loadAccounts() throws {
        accounts = try getAccountsUseCase.execute()
        accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
    }

    @MainActor
    private func loadTransactionsAndBalances() throws {
        let all = try getTransactionsUseCase.execute(filter: TransactionFilter())
        transfers = all.filter { $0.transferPairId != nil }
        transactionCountMap = all.reduce(into: [UUID: Int]()) { counts, tx in
            counts[tx.accountId, default: 0] += 1
        }
        balanceMap = try getAccountBalanceUseCase.executeAll()
    }

    // MARK: - Relative timestamp

    func relativeTimestamp(for transaction: Transaction) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(transaction.date) {
            return "Today, \(transaction.date.formatted(.dateTime.hour().minute()))"
        } else if calendar.isDateInYesterday(transaction.date) {
            return "Yesterday"
        } else {
            return transaction.date.formatted(.dateTime.month(.abbreviated).day())
        }
    }
}

// MARK: - Preview support

extension AccountsViewModel {
    static var preview: AccountsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = AccountsViewModel(container: container)

        let now = Date()
        let acctId0 = UUID()
        let acctId1 = UUID()
        let acctId2 = UUID()
        vm.accounts = [
            Account(id: acctId0, createdAt: now, name: "Premier Checking",   type: .chequing,   currency: "USD", openingBalance: 42850),
            Account(id: acctId1, createdAt: now, name: "High-Yield Reserve",  type: .savings,    currency: "USD", openingBalance: 215400),
            Account(id: acctId2, createdAt: now, name: "Capital Brokerage",   type: .investment, currency: "USD", openingBalance: 1026252),
        ]
        vm.accountMap = Dictionary(uniqueKeysWithValues: vm.accounts.map { ($0.id, $0) })
        vm.balanceMap = Dictionary(uniqueKeysWithValues: vm.accounts.map { ($0.id, $0.openingBalance) })
        vm.transactionCountMap = [acctId0: 14, acctId1: 3, acctId2: 27]

        let pairId = UUID()
        let calendar = Calendar.current
        vm.transfers = [
            Transaction(
                id: UUID(), createdAt: now, accountId: acctId0, amount: -5000,
                date: calendar.date(byAdding: .day, value: -2, to: now)!,
                merchant: "Transfer to High-Yield Reserve", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: pairId, isPending: false
            ),
        ]
        return vm
    }

    static var emptyPreview: AccountsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = AccountsViewModel(container: container)
        vm.accounts = []
        vm.accountMap = [:]
        vm.transfers = []
        return vm
    }
}

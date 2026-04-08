import SwiftUI

// MARK: - AccountsViewModel
// Owns use cases for net worth, accounts, recent transactions, and category lookups.
// Asset allocation percentages are computed from account type ratios.

@Observable
final class AccountsViewModel {

    // MARK: - State

    var accounts: [Account] = []
    var netWorth: Decimal = 0
    var netWorthDelta: String = ""
    var isDeltaPositive: Bool = true
    var recentTransactions: [Transaction] = []
    var accountMap: [UUID: Account] = [:]
    var categoryMap: [UUID: Category] = [:]
    var isLoading = false
    var errorMessage: String? = nil

    var netWorthFormatted: String {
        let value = NSDecimalNumber(decimal: abs(netWorth)).doubleValue
        return value.formatted(.currency(code: "USD").precision(.fractionLength(0)))
    }

    var currentDateFormatted: String {
        Date().formatted(.dateTime.month(.wide).day().year())
    }

    // MARK: - Asset Allocation (derived from account balances by type)

    var equitiesPercent: Double {
        allocationPercent(for: [.investment])
    }

    var fixedIncomePercent: Double {
        allocationPercent(for: [.savings])
    }

    var liquidityPercent: Double {
        allocationPercent(for: [.chequing, .cash])
    }

    private func allocationPercent(for types: [AccountType]) -> Double {
        let total = accounts.reduce(Decimal(0)) { $0 + max($1.balance, 0) }
        guard total > 0 else { return 0 }
        let sub = accounts.filter { types.contains($0.type) }.reduce(Decimal(0)) { $0 + max($1.balance, 0) }
        return NSDecimalNumber(decimal: sub / total).doubleValue
    }

    // MARK: - Use Cases

    private let getNetWorthUseCase: GetNetWorthUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase

    // MARK: - Init

    init(container: DependencyContainer) {
        self.getNetWorthUseCase = container.getNetWorth
        self.getAccountsUseCase = container.getAccounts
        self.getTransactionsUseCase = container.getTransactions
        self.getCategoriesUseCase = container.getCategories
    }

    // MARK: - Load

    @MainActor
    func load() {
        isLoading = true
        errorMessage = nil
        do {
            try loadNetWorth()
            try loadAccounts()
            try loadRecentTransactions()
            try loadCategories()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Private helpers

    @MainActor
    private func loadNetWorth() throws {
        let output = try getNetWorthUseCase.execute()
        netWorth = output.netWorth
        // Phase 1B: historical delta not yet tracked. Hardcode placeholder.
        netWorthDelta = "+4.2%"
        isDeltaPositive = true
    }

    @MainActor
    private func loadAccounts() throws {
        accounts = try getAccountsUseCase.execute()
        accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
    }

    @MainActor
    private func loadRecentTransactions() throws {
        let all = try getTransactionsUseCase.execute(filter: TransactionFilter())
        recentTransactions = Array(all.prefix(8))
    }

    @MainActor
    private func loadCategories() throws {
        let cats = try getCategoriesUseCase.execute(.init(includeSystem: false, parentId: nil))
        categoryMap = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, $0) })
    }

    // MARK: - Relative timestamp

    func relativeTimestamp(for transaction: Transaction) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(transaction.date) {
            return "Today"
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

        vm.netWorth = 1_284_502
        vm.netWorthDelta = "+4.2%"
        vm.isDeltaPositive = true

        let now = Date()
        let acctId0 = UUID()
        let acctId1 = UUID()
        let acctId2 = UUID()
        vm.accounts = [
            Account(id: acctId0, createdAt: now, name: "Premier Checking",  type: .chequing,   currency: "USD", balance: 42850),
            Account(id: acctId1, createdAt: now, name: "High-Yield Reserve", type: .savings,   currency: "USD", balance: 215400),
            Account(id: acctId2, createdAt: now, name: "Capital Brokerage",  type: .investment, currency: "USD", balance: 1026252),
        ]
        vm.accountMap = Dictionary(uniqueKeysWithValues: vm.accounts.map { ($0.id, $0) })

        let calendar = Calendar.current
        vm.recentTransactions = [
            Transaction(
                id: UUID(), createdAt: now, accountId: acctId0, amount: -124.50,
                date: calendar.date(byAdding: .day, value: -1, to: now)!,
                merchant: "Artisan Botany Supplies", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: acctId2, amount: 3204.00,
                date: calendar.date(byAdding: .day, value: -3, to: now)!,
                merchant: "Dividend Payment: CEDR", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: acctId0, amount: -2410.00,
                date: calendar.date(byAdding: .day, value: -5, to: now)!,
                merchant: "Cedarwood Property Tax", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
        ]
        return vm
    }
}

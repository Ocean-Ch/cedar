import SwiftUI

// MARK: - AccountGroup
// Editorial grouping for the Accounts screen. Type-based sections give the
// page rhythm and frame each account in its role (cash you can spend, debt
// you owe, capital you've placed). Order is fixed top→bottom.

enum AccountGroup: String, CaseIterable, Identifiable {
    case cash, credit, investments

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .cash:        "Cash"
        case .credit:      "Credit"
        case .investments: "Investments"
        }
    }

    /// Maps an `AccountType` to its display group. Chequing / savings / cash
    /// all share the "Cash" rhythm because the user interacts with them the
    /// same way day-to-day.
    static func group(for type: AccountType) -> AccountGroup {
        switch type {
        case .chequing, .savings, .cash: .cash
        case .credit:                    .credit
        case .investment:                .investments
        }
    }
}

// MARK: - AccountsViewModel

@Observable
final class AccountsViewModel {

    // MARK: - State

    var accounts: [Account] = []
    var transfers: [Transaction] = []
    var accountMap: [UUID: Account] = [:]
    var balanceMap: [UUID: Decimal] = [:]
    var transactionCountMap: [UUID: Int] = [:]
    /// Per-account 30-day balance trajectory, oldest → newest. Used by the
    /// per-card sparkline.
    var sparklineMap: [UUID: [Double]] = [:]
    var isLoading = false
    var errorMessage: String? = nil

    /// Sum of every positive live balance. Sign-based — an overdrawn chequing
    /// account counts toward liabilities, not assets, regardless of type.
    var assetsTotal: Decimal = 0
    /// Sum of `|balance|` across accounts whose live balance is negative.
    var liabilitiesTotal: Decimal = 0
    /// Display currency for the composition strip. We pick the most common
    /// currency across the user's accounts and use that — Cedar is single
    /// currency in practice today, so this just resolves the empty case
    /// gracefully.
    var primaryCurrency: String = "USD"

    var hasAccounts: Bool { !accounts.isEmpty }

    /// Accounts bucketed by `AccountGroup` in display order. Empty groups are
    /// omitted so the page never renders a header with nothing under it.
    var groupedAccounts: [(group: AccountGroup, accounts: [Account])] {
        AccountGroup.allCases.compactMap { group in
            let items = accounts.filter { AccountGroup.group(for: $0.type) == group }
            return items.isEmpty ? nil : (group, items)
        }
    }

    // MARK: - Use Cases

    private let getAccountsUseCase: GetAccountsUseCase
    private let getAccountBalanceUseCase: GetAccountBalanceUseCase
    private let getTransactionsUseCase: GetTransactionsUseCase
    private let updateAccountUseCase: UpdateAccountUseCase
    private let deleteAccountUseCase: DeleteAccountUseCase

    private let sparklineDays = 30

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

    /// Loads transactions, live balances, sparklines, and the composition
    /// totals in a single pass — one transaction fetch fuels every derived
    /// value below so the screen stays cheap to re-render.
    @MainActor
    private func loadTransactionsAndBalances() throws {
        let all = try getTransactionsUseCase.execute(filter: TransactionFilter())
        transfers = all.filter { $0.transferPairId != nil }
        transactionCountMap = all.reduce(into: [UUID: Int]()) { counts, tx in
            counts[tx.accountId, default: 0] += 1
        }
        balanceMap = try getAccountBalanceUseCase.executeAll()

        // Sparkline per account — bucket transactions once instead of
        // filtering for each account.
        let txByAccount = Dictionary(grouping: all, by: { $0.accountId })
        sparklineMap = accounts.reduce(into: [UUID: [Double]]()) { dict, account in
            let live = balanceMap[account.id] ?? account.openingBalance
            dict[account.id] = makeSparkline(
                liveBalance: live,
                transactions: txByAccount[account.id] ?? []
            )
        }

        recomputeComposition()
    }

    /// Sign-based asset/liability split. Resolved at load time so the
    /// composition strip can render synchronously from cached state.
    private func recomputeComposition() {
        var assets = Decimal.zero
        var liabilities = Decimal.zero
        for account in accounts {
            let balance = balanceMap[account.id] ?? account.openingBalance
            if balance > 0 {
                assets += balance
            } else if balance < 0 {
                liabilities += -balance
            }
        }
        assetsTotal = assets
        liabilitiesTotal = liabilities
        primaryCurrency = mostCommonCurrency()
    }

    private func mostCommonCurrency() -> String {
        let counts = accounts.reduce(into: [String: Int]()) { $0[$1.currency, default: 0] += 1 }
        return counts.max(by: { $0.value < $1.value })?.key ?? "USD"
    }

    /// Builds a `sparklineDays`-long series of end-of-day balances ending
    /// today. Works backwards from the *current* live balance by subtracting
    /// transactions that landed after each cutoff. Cheap for small ledgers
    /// and correct independent of transaction ordering.
    private func makeSparkline(liveBalance: Decimal, transactions: [Transaction]) -> [Double] {
        let calendar = Calendar.current
        let todayEnd = calendar.startOfDay(for: Date())
            .addingTimeInterval(24 * 60 * 60)

        return (0..<sparklineDays).map { offset in
            // End-of-day cutoff for the i-th most recent day. offset=0 → end
            // of today, offset=29 → end of 29 days ago.
            let cutoff = calendar.date(byAdding: .day, value: -offset, to: todayEnd)!
            let afterCutoff = transactions
                .filter { $0.date >= cutoff }
                .reduce(Decimal.zero) { $0 + $1.amount }
            return NSDecimalNumber(decimal: liveBalance - afterCutoff).doubleValue
        }
        .reversed()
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
        vm.assetsTotal = 42850 + 215400 + 1026252
        vm.liabilitiesTotal = 0
        vm.primaryCurrency = "USD"
        vm.sparklineMap = [
            acctId0: [42_000, 42_200, 42_100, 42_400, 42_600, 42_500, 42_850],
            acctId1: [214_900, 215_000, 215_100, 215_200, 215_300, 215_400, 215_400],
            acctId2: [1_010_000, 1_014_500, 1_018_000, 1_021_300, 1_023_100, 1_025_000, 1_026_252],
        ]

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

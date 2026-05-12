import Foundation

/// Computes the live balance for an account as `openingBalance + sum(transactions)`.
///
/// Transfers between accounts are *included* in the sum on each side: a
/// transfer-out is a real outflow on the source account, and the matching
/// transfer-in is a real inflow on the destination.
///
/// The repo stores only opening balances; this use case is the single way
/// the rest of the app reads a current balance.
struct GetAccountBalanceUseCase {

    struct Input {
        var id: UUID
    }

    private let accounts: AccountRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol

    init(accounts: AccountRepositoryProtocol, transactions: TransactionRepositoryProtocol) {
        self.accounts = accounts
        self.transactions = transactions
    }

    /// Computes the live balance for a single account.
    func execute(_ input: Input) throws -> Decimal {
        guard let account = try accounts.fetch(id: input.id) else {
            throw AppError.notFound
        }
        let all = try transactions.fetchAll(filter: TransactionFilter(accountId: input.id))
        let txTotal = all.reduce(Decimal.zero) { $0 + $1.amount }
        return account.openingBalance + txTotal
    }

    /// Computes live balances for every account in one pass. Cheaper than
    /// calling `execute(_:)` N times because it issues a single transaction
    /// fetch and buckets the results by account.
    func executeAll() throws -> [UUID: Decimal] {
        let allAccounts = try accounts.fetchAll()
        let allTransactions = try transactions.fetchAll(filter: TransactionFilter())
        let txByAccount = Dictionary(grouping: allTransactions, by: { $0.accountId })
        return Dictionary(uniqueKeysWithValues: allAccounts.map { account in
            let sum = (txByAccount[account.id] ?? []).reduce(Decimal.zero) { $0 + $1.amount }
            return (account.id, account.openingBalance + sum)
        })
    }
}

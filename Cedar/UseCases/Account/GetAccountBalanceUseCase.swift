import Foundation

/// Computes the live balance for an account. See `AccountBalanceCalculator`
/// for the rule: ledger accounts are `openingBalance + sum(posted
/// transactions)`; market-valued accounts (brokerages linked through Plaid
/// Investments) are their latest value snapshot.
///
/// Transfers between accounts are *included* in the sum on each side: a
/// transfer-out is a real outflow on the source account, and the matching
/// transfer-in is a real inflow on the destination.
///
/// Pending transactions are *excluded* (see `Sequence.posted`) so the balance
/// tracks the bank's posted balance rather than drifting when a pending charge
/// later posts.
///
/// The repo stores only opening balances; this use case is the single way
/// the rest of the app reads a current balance.
struct GetAccountBalanceUseCase {

    struct Input {
        var id: UUID
    }

    private let accounts: AccountRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol
    private let valueSnapshots: AccountValueSnapshotRepositoryProtocol

    init(
        accounts: AccountRepositoryProtocol,
        transactions: TransactionRepositoryProtocol,
        valueSnapshots: AccountValueSnapshotRepositoryProtocol
    ) {
        self.accounts = accounts
        self.transactions = transactions
        self.valueSnapshots = valueSnapshots
    }

    /// Computes the live balance for a single account.
    func execute(_ input: Input) throws -> Decimal {
        guard let account = try accounts.fetch(id: input.id) else {
            throw AppError.notFound
        }
        let balances = AccountBalanceCalculator.balances(
            accounts: [account],
            transactions: try transactions.fetchAll(filter: TransactionFilter(accountId: input.id)),
            valueSnapshots: try valueSnapshots.fetchAll().filter { $0.accountId == input.id }
        )
        return balances[account.id] ?? account.openingBalance
    }

    /// Computes live balances for every account in one pass. Cheaper than
    /// calling `execute(_:)` N times because it issues a single transaction
    /// fetch and buckets the results by account.
    func executeAll() throws -> [UUID: Decimal] {
        AccountBalanceCalculator.balances(
            accounts: try accounts.fetchAll(),
            transactions: try transactions.fetchAll(filter: TransactionFilter()),
            valueSnapshots: try valueSnapshots.fetchAll()
        )
    }
}

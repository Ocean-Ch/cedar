import Foundation

/// Computes the live balance for an account by summing all non-transfer transactions plus the opening balance.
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

    func execute(_ input: Input) throws -> Decimal {
        guard let account = try accounts.fetch(id: input.id) else {
            throw AppError.notFound
        }
        let allTransactions = try transactions.fetchAll(filter: TransactionFilter(accountId: input.id))
        let transactionTotal = allTransactions
            .filter { $0.transferPairId == nil }
            .reduce(Decimal.zero) { $0 + $1.amount }
        return account.balance + transactionTotal
    }
}

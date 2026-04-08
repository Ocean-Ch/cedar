import Foundation

/// Deletes an account. Fails if the account has any transactions.
struct DeleteAccountUseCase {

    struct Input {
        var id: UUID
    }

    private let accounts: AccountRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol

    init(accounts: AccountRepositoryProtocol, transactions: TransactionRepositoryProtocol) {
        self.accounts = accounts
        self.transactions = transactions
    }

    func execute(_ input: Input) throws {
        guard try accounts.fetch(id: input.id) != nil else {
            throw AppError.notFound
        }
        let existing = try transactions.fetchAll(filter: TransactionFilter(accountId: input.id))
        guard existing.isEmpty else {
            throw AppError.validationFailed("Cannot delete account with existing transactions")
        }
        try accounts.delete(id: input.id)
    }
}

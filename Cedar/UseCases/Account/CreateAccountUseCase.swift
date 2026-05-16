import Foundation

/// Creates a new account after validating inputs.
struct CreateAccountUseCase {

    struct Input {
        var name: String
        var type: AccountType
        var currency: String
        var openingBalance: Decimal
    }

    private let accounts: AccountRepositoryProtocol

    init(accounts: AccountRepositoryProtocol) {
        self.accounts = accounts
    }

    func execute(_ input: Input) throws -> Account {
        guard !input.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Account name cannot be empty")
        }
        guard !input.currency.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Currency cannot be empty")
        }

        let account = Account(
            id: UUID(),
            createdAt: Date(),
            name: input.name,
            type: input.type,
            currency: input.currency.uppercased(),
            openingBalance: input.openingBalance
        )

        try accounts.save(account)
        return account
    }
}

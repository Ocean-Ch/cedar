import Foundation

/// Updates mutable fields on an existing account.
struct UpdateAccountUseCase {

    struct Input {
        var id: UUID
        var name: String?
        var type: AccountType?
        var currency: String?
    }

    private let accounts: AccountRepositoryProtocol

    init(accounts: AccountRepositoryProtocol) {
        self.accounts = accounts
    }

    func execute(_ input: Input) throws -> Account {
        guard var account = try accounts.fetch(id: input.id) else {
            throw AppError.notFound
        }
        if let name = input.name {
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw AppError.validationFailed("Account name cannot be empty")
            }
            account.name = name
        }
        if let type = input.type {
            account.type = type
        }
        if let currency = input.currency {
            guard !currency.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw AppError.validationFailed("Currency cannot be empty")
            }
            account.currency = currency.uppercased()
        }

        try accounts.save(account)
        return account
    }
}

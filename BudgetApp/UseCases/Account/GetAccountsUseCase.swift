import Foundation

/// Returns all accounts.
struct GetAccountsUseCase {

    private let accounts: AccountRepositoryProtocol

    init(accounts: AccountRepositoryProtocol) {
        self.accounts = accounts
    }

    func execute() throws -> [Account] {
        try accounts.fetchAll()
    }
}

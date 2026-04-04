import Foundation
@testable import BudgetApp

class MockAccountRepository: AccountRepositoryProtocol {
    private(set) var saved: [Account] = []
    private(set) var deleted: [UUID] = []

    func fetchAll() throws -> [Account] {
        saved
    }

    func fetch(id: UUID) throws -> Account? {
        saved.first { $0.id == id }
    }

    func save(_ account: Account) throws {
        if let index = saved.firstIndex(where: { $0.id == account.id }) {
            saved[index] = account
        } else {
            saved.append(account)
        }
    }

    func delete(id: UUID) throws {
        deleted.append(id)
        saved.removeAll { $0.id == id }
    }

    func updateBalance(id: UUID, newBalance: Decimal) throws {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].balance = newBalance
    }
}

import Foundation
@testable import BudgetApp

class MockLiabilityRepository: LiabilityRepositoryProtocol {
    private(set) var saved: [Liability] = []
    private(set) var deleted: [UUID] = []

    func fetchAll() throws -> [Liability] {
        saved
    }

    func fetch(id: UUID) throws -> Liability? {
        saved.first { $0.id == id }
    }

    func save(_ liability: Liability) throws {
        if let index = saved.firstIndex(where: { $0.id == liability.id }) {
            saved[index] = liability
        } else {
            saved.append(liability)
        }
    }

    func delete(id: UUID) throws {
        deleted.append(id)
        saved.removeAll { $0.id == id }
    }

    func updateBalance(id: UUID, newBalance: Decimal) throws {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].currentBalance = newBalance
    }
}

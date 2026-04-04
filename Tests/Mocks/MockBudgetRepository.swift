import Foundation
@testable import BudgetApp

class MockBudgetRepository: BudgetRepositoryProtocol {
    private(set) var saved: [Budget] = []
    private(set) var deleted: [UUID] = []

    func fetchAll() throws -> [Budget] {
        saved
    }

    func fetch(id: UUID) throws -> Budget? {
        saved.first { $0.id == id }
    }

    func fetch(categoryId: UUID) throws -> Budget? {
        saved.first { $0.categoryId == categoryId }
    }

    func save(_ budget: Budget) throws {
        if let index = saved.firstIndex(where: { $0.id == budget.id }) {
            saved[index] = budget
        } else {
            saved.append(budget)
        }
    }

    func delete(id: UUID) throws {
        deleted.append(id)
        saved.removeAll { $0.id == id }
    }
}

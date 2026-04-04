import Foundation
@testable import BudgetApp

// Qualify BudgetApp.Category to avoid ambiguity with objc_category from the Objective-C runtime.
typealias BudgetCategory = BudgetApp.Category

class MockCategoryRepository: CategoryRepositoryProtocol {
    private(set) var saved: [BudgetCategory] = []
    private(set) var deleted: [UUID] = []

    func fetchAll() throws -> [BudgetCategory] {
        saved
    }

    func fetch(id: UUID) throws -> BudgetCategory? {
        saved.first { $0.id == id }
    }

    func fetchChildren(of parentId: UUID) throws -> [BudgetCategory] {
        saved.filter { $0.parentCategoryId == parentId }
    }

    func save(_ category: BudgetCategory) throws {
        if let index = saved.firstIndex(where: { $0.id == category.id }) {
            saved[index] = category
        } else {
            saved.append(category)
        }
    }

    func delete(id: UUID) throws {
        deleted.append(id)
        saved.removeAll { $0.id == id }
    }
}

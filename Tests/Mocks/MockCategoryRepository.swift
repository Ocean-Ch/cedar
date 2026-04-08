import Foundation
@testable import Cedar

// Qualify Cedar.Category to avoid ambiguity with objc_category from the Objective-C runtime.
typealias CedarCategory = Cedar.Category

class MockCategoryRepository: CategoryRepositoryProtocol {
    private(set) var saved: [CedarCategory] = []
    private(set) var deleted: [UUID] = []

    func fetchAll() throws -> [CedarCategory] {
        saved
    }

    func fetch(id: UUID) throws -> CedarCategory? {
        saved.first { $0.id == id }
    }

    func fetchChildren(of parentId: UUID) throws -> [CedarCategory] {
        saved.filter { $0.parentCategoryId == parentId }
    }

    func save(_ category: CedarCategory) throws {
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

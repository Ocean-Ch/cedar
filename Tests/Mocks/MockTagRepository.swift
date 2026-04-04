import Foundation
@testable import BudgetApp

class MockTagRepository: TagRepositoryProtocol {
    private(set) var saved: [Tag] = []
    private(set) var deleted: [UUID] = []
    private(set) var tagAssignments: [UUID: [UUID]] = [:]  // transactionId → tagIds

    func fetchAll() throws -> [Tag] {
        saved
    }

    func fetch(id: UUID) throws -> Tag? {
        saved.first { $0.id == id }
    }

    func save(_ tag: Tag) throws {
        if let index = saved.firstIndex(where: { $0.id == tag.id }) {
            saved[index] = tag
        } else {
            saved.append(tag)
        }
    }

    func delete(id: UUID) throws {
        deleted.append(id)
        saved.removeAll { $0.id == id }
        for key in tagAssignments.keys {
            tagAssignments[key]?.removeAll { $0 == id }
        }
    }

    func fetchTags(for transactionId: UUID) throws -> [Tag] {
        let ids = tagAssignments[transactionId] ?? []
        return saved.filter { ids.contains($0.id) }
    }

    func setTags(_ tagIds: [UUID], for transactionId: UUID) throws {
        tagAssignments[transactionId] = tagIds
    }
}

import Foundation
@testable import BudgetApp

class MockRuleRepository: RuleRepositoryProtocol {
    private(set) var saved: [Rule] = []
    private(set) var deleted: [UUID] = []

    func fetchAll() throws -> [Rule] {
        saved.sorted { $0.priority < $1.priority }
    }

    func fetchActive() throws -> [Rule] {
        saved.filter { $0.isActive }.sorted { $0.priority < $1.priority }
    }

    func fetch(id: UUID) throws -> Rule? {
        saved.first { $0.id == id }
    }

    func save(_ rule: Rule) throws {
        if let index = saved.firstIndex(where: { $0.id == rule.id }) {
            saved[index] = rule
        } else {
            saved.append(rule)
        }
    }

    func delete(id: UUID) throws {
        deleted.append(id)
        saved.removeAll { $0.id == id }
    }

    func updatePriorities(_ orderedIds: [UUID]) throws {
        for (index, id) in orderedIds.enumerated() {
            guard let ruleIndex = saved.firstIndex(where: { $0.id == id }) else { continue }
            saved[ruleIndex].priority = index
        }
    }
}

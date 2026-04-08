import Foundation

/// Data access contract for rules. No business logic — persistence only.
protocol RuleRepositoryProtocol {
    func fetchAll() throws -> [Rule]
    func fetchActive() throws -> [Rule]
    func fetch(id: UUID) throws -> Rule?
    func save(_ rule: Rule) throws
    func delete(id: UUID) throws
    func updatePriorities(_ orderedIds: [UUID]) throws
}

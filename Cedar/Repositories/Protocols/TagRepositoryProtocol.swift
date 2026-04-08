import Foundation

/// Data access contract for tags. No business logic — persistence only.
protocol TagRepositoryProtocol {
    func fetchAll() throws -> [Tag]
    func fetch(id: UUID) throws -> Tag?
    func save(_ tag: Tag) throws
    func delete(id: UUID) throws
    func fetchTags(for transactionId: UUID) throws -> [Tag]
    func setTags(_ tagIds: [UUID], for transactionId: UUID) throws
}

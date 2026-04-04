import Foundation

/// Data access contract for categories. No business logic — persistence only.
protocol CategoryRepositoryProtocol {
    func fetchAll() throws -> [Category]
    func fetch(id: UUID) throws -> Category?
    func fetchChildren(of parentId: UUID) throws -> [Category]
    func save(_ category: Category) throws
    func delete(id: UUID) throws
}

import Foundation

/// Data access contract for budgets. No business logic — persistence only.
protocol BudgetRepositoryProtocol {
    func fetchAll() throws -> [Budget]
    func fetch(id: UUID) throws -> Budget?
    func fetch(categoryId: UUID) throws -> Budget?
    func save(_ budget: Budget) throws
    func delete(id: UUID) throws
}

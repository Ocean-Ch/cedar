import Foundation

/// Data access contract for liabilities. No business logic — persistence only.
protocol LiabilityRepositoryProtocol {
    func fetchAll() throws -> [Liability]
    func fetch(id: UUID) throws -> Liability?
    func save(_ liability: Liability) throws
    func delete(id: UUID) throws
    func updateBalance(id: UUID, newBalance: Decimal) throws
}

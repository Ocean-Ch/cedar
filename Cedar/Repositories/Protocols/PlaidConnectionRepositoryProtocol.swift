import Foundation

/// Data access contract for Plaid connections. No business logic —
/// persistence only.
protocol PlaidConnectionRepositoryProtocol {
    func fetchAll() throws -> [PlaidConnection]
    func fetch(id: UUID) throws -> PlaidConnection?
    func save(_ connection: PlaidConnection) throws
    func delete(id: UUID) throws
}

import Foundation

/// Data access contract for accounts. No business logic — persistence only.
protocol AccountRepositoryProtocol {
    func fetchAll() throws -> [Account]
    func fetch(id: UUID) throws -> Account?
    func save(_ account: Account) throws
    func delete(id: UUID) throws
    func updateBalance(id: UUID, newBalance: Decimal) throws
}

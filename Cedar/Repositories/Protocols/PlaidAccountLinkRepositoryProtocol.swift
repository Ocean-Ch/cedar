import Foundation

/// Data access contract for Plaid → Cedar account mappings. No business
/// logic — persistence only.
protocol PlaidAccountLinkRepositoryProtocol {
    func fetchAll() throws -> [PlaidAccountLink]
    func fetch(connectionId: UUID) throws -> [PlaidAccountLink]
    func fetch(plaidAccountId: String) throws -> PlaidAccountLink?
    func save(_ link: PlaidAccountLink) throws
    func delete(id: UUID) throws
    func deleteAll(connectionId: UUID) throws
}

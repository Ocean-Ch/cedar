import Foundation

/// Data access contract for assets. No business logic — persistence only.
protocol AssetRepositoryProtocol {
    func fetchAll() throws -> [Asset]
    func fetch(id: UUID) throws -> Asset?
    func save(_ asset: Asset) throws
    func delete(id: UUID) throws
    func updateValuation(id: UUID, value: Decimal, source: ValuationSource) throws
}

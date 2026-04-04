import Foundation
@testable import BudgetApp

class MockAssetRepository: AssetRepositoryProtocol {
    private(set) var saved: [Asset] = []
    private(set) var deleted: [UUID] = []

    func fetchAll() throws -> [Asset] {
        saved
    }

    func fetch(id: UUID) throws -> Asset? {
        saved.first { $0.id == id }
    }

    func save(_ asset: Asset) throws {
        if let index = saved.firstIndex(where: { $0.id == asset.id }) {
            saved[index] = asset
        } else {
            saved.append(asset)
        }
    }

    func delete(id: UUID) throws {
        deleted.append(id)
        saved.removeAll { $0.id == id }
    }

    func updateValuation(id: UUID, value: Decimal, source: ValuationSource) throws {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].currentValue = value
        saved[index].valuationSource = source
        saved[index].valuedAt = Date()
    }
}

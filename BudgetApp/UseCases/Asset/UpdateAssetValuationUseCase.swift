import Foundation

/// Updates the current value and valuation source of an asset.
struct UpdateAssetValuationUseCase {

    struct Input {
        var id: UUID
        var currentValue: Decimal
        var source: ValuationSource
    }

    private let assets: AssetRepositoryProtocol

    init(assets: AssetRepositoryProtocol) {
        self.assets = assets
    }

    func execute(_ input: Input) throws -> Asset {
        guard try assets.fetch(id: input.id) != nil else {
            throw AppError.notFound
        }
        guard input.currentValue >= 0 else {
            throw AppError.validationFailed("Current value cannot be negative")
        }
        try assets.updateValuation(id: input.id, value: input.currentValue, source: input.source)
        guard let updated = try assets.fetch(id: input.id) else {
            throw AppError.unknown
        }
        return updated
    }
}

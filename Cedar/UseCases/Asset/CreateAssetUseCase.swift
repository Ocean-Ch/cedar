import Foundation

/// Creates a new non-financial asset.
struct CreateAssetUseCase {

    struct Input {
        var name: String
        var type: AssetType
        var purchasePrice: Decimal?
        var purchaseDate: Date?
        var currentValue: Decimal
        var metadata: [String: String]
        var notes: String?
    }

    private let assets: AssetRepositoryProtocol

    init(assets: AssetRepositoryProtocol) {
        self.assets = assets
    }

    func execute(_ input: Input) throws -> Asset {
        guard !input.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Asset name cannot be empty")
        }
        guard input.currentValue >= 0 else {
            throw AppError.validationFailed("Current value cannot be negative")
        }

        let now = Date()
        let asset = Asset(
            id: UUID(),
            createdAt: now,
            name: input.name,
            type: input.type,
            purchasePrice: input.purchasePrice,
            purchaseDate: input.purchaseDate,
            currentValue: input.currentValue,
            valuationSource: .manual,
            valuedAt: now,
            metadata: input.metadata,
            notes: input.notes
        )

        try assets.save(asset)
        return asset
    }
}

import Foundation

/// Updates mutable fields on an existing asset (excluding valuation — use UpdateAssetValuationUseCase for that).
struct UpdateAssetUseCase {

    struct Input {
        var id: UUID
        var name: String?
        var type: AssetType?
        var purchasePrice: Decimal?
        var purchaseDate: Date?
        var notes: String?
        var metadata: [String: String]?
    }

    private let assets: AssetRepositoryProtocol

    init(assets: AssetRepositoryProtocol) {
        self.assets = assets
    }

    func execute(_ input: Input) throws -> Asset {
        guard var asset = try assets.fetch(id: input.id) else {
            throw AppError.notFound
        }
        if let name = input.name {
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw AppError.validationFailed("Asset name cannot be empty")
            }
            asset.name = name
        }
        if let type = input.type { asset.type = type }
        if let price = input.purchasePrice { asset.purchasePrice = price }
        if let date = input.purchaseDate { asset.purchaseDate = date }
        if let notes = input.notes { asset.notes = notes }
        if let metadata = input.metadata { asset.metadata = metadata }

        try assets.save(asset)
        return asset
    }
}

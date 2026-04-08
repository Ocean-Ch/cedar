import Foundation

/// Deletes an asset.
struct DeleteAssetUseCase {

    struct Input {
        var id: UUID
    }

    private let assets: AssetRepositoryProtocol

    init(assets: AssetRepositoryProtocol) {
        self.assets = assets
    }

    func execute(_ input: Input) throws {
        guard try assets.fetch(id: input.id) != nil else {
            throw AppError.notFound
        }
        try assets.delete(id: input.id)
    }
}

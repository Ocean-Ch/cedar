import Foundation

/// Returns all assets.
struct GetAssetsUseCase {

    private let assets: AssetRepositoryProtocol

    init(assets: AssetRepositoryProtocol) {
        self.assets = assets
    }

    func execute() throws -> [Asset] {
        try assets.fetchAll()
    }
}

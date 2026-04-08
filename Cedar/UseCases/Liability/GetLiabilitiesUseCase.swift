import Foundation

/// Returns all liabilities.
struct GetLiabilitiesUseCase {

    private let liabilities: LiabilityRepositoryProtocol

    init(liabilities: LiabilityRepositoryProtocol) {
        self.liabilities = liabilities
    }

    func execute() throws -> [Liability] {
        try liabilities.fetchAll()
    }
}

import Foundation

/// Deletes a liability.
struct DeleteLiabilityUseCase {

    struct Input {
        var id: UUID
    }

    private let liabilities: LiabilityRepositoryProtocol

    init(liabilities: LiabilityRepositoryProtocol) {
        self.liabilities = liabilities
    }

    func execute(_ input: Input) throws {
        guard try liabilities.fetch(id: input.id) != nil else {
            throw AppError.notFound
        }
        try liabilities.delete(id: input.id)
    }
}

import Foundation

/// Updates mutable fields on an existing liability.
struct UpdateLiabilityUseCase {

    struct Input {
        var id: UUID
        var name: String?
        var type: LiabilityType?
        var originalAmount: Decimal?
        var currentBalance: Decimal?
        var interestRate: Decimal?
        var linkedAssetId: UUID?
        var linkedAccountId: UUID?
        var notes: String?
    }

    private let liabilities: LiabilityRepositoryProtocol

    init(liabilities: LiabilityRepositoryProtocol) {
        self.liabilities = liabilities
    }

    func execute(_ input: Input) throws -> Liability {
        guard var liability = try liabilities.fetch(id: input.id) else {
            throw AppError.notFound
        }
        if let name = input.name {
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw AppError.validationFailed("Liability name cannot be empty")
            }
            liability.name = name
        }
        if let type = input.type { liability.type = type }
        if let amount = input.originalAmount { liability.originalAmount = amount }
        if let balance = input.currentBalance { liability.currentBalance = balance }
        if let rate = input.interestRate { liability.interestRate = rate }
        if let assetId = input.linkedAssetId { liability.linkedAssetId = assetId }
        if let accountId = input.linkedAccountId { liability.linkedAccountId = accountId }
        if let notes = input.notes { liability.notes = notes }

        try liabilities.save(liability)
        return liability
    }
}

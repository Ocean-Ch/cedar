import Foundation

/// Creates a new liability.
struct CreateLiabilityUseCase {

    struct Input {
        var name: String
        var type: LiabilityType
        var originalAmount: Decimal
        var currentBalance: Decimal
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
        guard !input.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Liability name cannot be empty")
        }
        guard input.originalAmount >= 0 else {
            throw AppError.validationFailed("Original amount cannot be negative")
        }
        guard input.currentBalance >= 0 else {
            throw AppError.validationFailed("Current balance cannot be negative")
        }

        let liability = Liability(
            id: UUID(),
            createdAt: Date(),
            name: input.name,
            type: input.type,
            originalAmount: input.originalAmount,
            currentBalance: input.currentBalance,
            interestRate: input.interestRate,
            linkedAssetId: input.linkedAssetId,
            linkedAccountId: input.linkedAccountId,
            notes: input.notes
        )

        try liabilities.save(liability)
        return liability
    }
}

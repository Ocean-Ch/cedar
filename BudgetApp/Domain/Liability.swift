import Foundation

struct Liability: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var name: String
    var type: LiabilityType
    var originalAmount: Decimal
    var currentBalance: Decimal
    var interestRate: Decimal?
    var linkedAssetId: UUID?
    var linkedAccountId: UUID?
    var notes: String?
}

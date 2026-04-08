import Foundation

struct Asset: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var name: String
    var type: AssetType
    var purchasePrice: Decimal?
    var purchaseDate: Date?
    var currentValue: Decimal
    var valuationSource: ValuationSource
    var valuedAt: Date
    var metadata: [String: String]
    var notes: String?
}

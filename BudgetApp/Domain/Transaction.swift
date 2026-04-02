import Foundation

struct Transaction: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var accountId: UUID
    var amount: Decimal
    var date: Date
    var merchant: String
    var note: String?
    var categoryId: UUID?
    var receiptImagePath: String?
    var isRecurring: Bool
    var recurrenceRule: String?
    var transferPairId: UUID?
    var isPending: Bool
}

import Foundation

struct Account: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var name: String
    var type: AccountType
    var currency: String
    var balance: Decimal
}

import Foundation

enum AccountType: String, Codable, CaseIterable {
    case chequing
    case savings
    case credit
    case investment
    case cash
}

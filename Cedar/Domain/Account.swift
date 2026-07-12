import Foundation

// Hashable so an account can be a `navigationDestination(item:)` push value.
struct Account: Equatable, Hashable, Identifiable {
    let id: UUID
    let createdAt: Date
    var name: String
    var type: AccountType
    var currency: String
    /// The balance recorded when the account was added to Cedar. The
    /// **live** balance is derived: `openingBalance + sum(transactions)`,
    /// always computed via `GetAccountBalanceUseCase`. This field is only
    /// written at account creation time and never adjusted by transaction
    /// activity.
    var openingBalance: Decimal
}

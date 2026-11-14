import Foundation

/// Data access contract for investment positions. No business logic —
/// persistence only.
protocol InvestmentHoldingRepositoryProtocol {
    func fetchAll() throws -> [InvestmentHolding]
    func fetch(accountId: UUID) throws -> [InvestmentHolding]
    /// Atomically swaps an account's positions for `holdings` — positions the
    /// brokerage no longer reports (a sold-out ticker) disappear.
    func replace(accountId: UUID, with holdings: [InvestmentHolding]) throws
}

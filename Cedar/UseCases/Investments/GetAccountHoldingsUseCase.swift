import Foundation

/// An investment account's positions as of its latest sync, largest first,
/// with totals for the holdings list.
struct GetAccountHoldingsUseCase {

    struct Output: Equatable {
        /// Largest position first.
        var holdings: [InvestmentHolding]
        var totalValue: Decimal
        /// Sum of cost basis, only when every position reports one — a
        /// partial sum would overstate the gain.
        var totalCostBasis: Decimal?
        /// The oldest price among the positions: everything shown is at least
        /// this current. `nil` with no positions.
        var asOf: Date?

        var totalGain: Decimal? { totalCostBasis.map { totalValue - $0 } }

        /// Each position's share of the account, 0…1.
        func weight(of holding: InvestmentHolding) -> Decimal {
            totalValue == 0 ? 0 : holding.value / totalValue
        }

        static let empty = Output(holdings: [], totalValue: 0, totalCostBasis: nil, asOf: nil)
    }

    private let holdings: InvestmentHoldingRepositoryProtocol

    init(holdings: InvestmentHoldingRepositoryProtocol) {
        self.holdings = holdings
    }

    func execute(accountId: UUID) throws -> Output {
        let positions = try holdings.fetch(accountId: accountId)
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.name < $1.name }
        let bases = positions.compactMap(\.costBasis)
        return Output(
            holdings: positions,
            totalValue: positions.reduce(0) { $0 + $1.value },
            totalCostBasis: !positions.isEmpty && bases.count == positions.count
                ? bases.reduce(0, +) : nil,
            asOf: positions.map(\.asOf).min())
    }
}

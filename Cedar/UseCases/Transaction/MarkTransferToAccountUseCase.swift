import Foundation

/// Records an existing outflow as a transfer into a market-valued account —
/// e.g. a Chase payment to Fidelity. The brokerage's Plaid link carries no
/// transactions, so there is no arriving leg for `MarkTransferUseCase` to pair
/// with; this adds one (see `BrokerageContribution`) and pairs the two, which
/// takes the outflow out of spending.
struct MarkTransferToAccountUseCase {

    struct Input {
        var transactionId: UUID
        var toAccountId: UUID
    }

    private let transactions: TransactionRepositoryProtocol
    private let accounts: AccountRepositoryProtocol
    private let valueSnapshots: AccountValueSnapshotRepositoryProtocol

    init(
        transactions: TransactionRepositoryProtocol,
        accounts: AccountRepositoryProtocol,
        valueSnapshots: AccountValueSnapshotRepositoryProtocol
    ) {
        self.transactions = transactions
        self.accounts = accounts
        self.valueSnapshots = valueSnapshots
    }

    /// Returns the new contribution leg.
    @discardableResult
    func execute(_ input: Input) throws -> Transaction {
        guard let outflow = try transactions.fetch(id: input.transactionId),
              let destination = try accounts.fetch(id: input.toAccountId) else {
            throw AppError.notFound
        }
        let destinationIds = Set(BrokerageContribution.destinations(
            accounts: [destination], valueSnapshots: try valueSnapshots.fetchAll()).map(\.id))
        guard destinationIds.contains(destination.id) else {
            throw AppError.validationFailed(
                "\(destination.name) keeps its own ledger. Pair this with the matching deposit there instead.")
        }
        let (paired, leg) = try BrokerageContribution.link(
            outflow, into: destination, from: try accounts.fetch(id: outflow.accountId))
        try transactions.saveAll([paired, leg])
        return leg
    }
}

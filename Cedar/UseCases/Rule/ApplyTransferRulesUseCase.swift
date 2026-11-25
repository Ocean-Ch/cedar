import Foundation

/// Applies every active "Transfer to account" rule to the existing ledger:
/// each matching, unpaired outflow becomes a transfer into the rule's
/// market-valued account (see `BrokerageContribution`). Run when such a rule
/// is saved so it takes effect at once; the sync runs the same pass after
/// every import.
struct ApplyTransferRulesUseCase {

    struct Output {
        /// Outflows newly recorded as transfers.
        var linked: Int
    }

    private let transactions: TransactionRepositoryProtocol
    private let accounts: AccountRepositoryProtocol
    private let rules: RuleRepositoryProtocol
    private let valueSnapshots: AccountValueSnapshotRepositoryProtocol

    init(
        transactions: TransactionRepositoryProtocol,
        accounts: AccountRepositoryProtocol,
        rules: RuleRepositoryProtocol,
        valueSnapshots: AccountValueSnapshotRepositoryProtocol
    ) {
        self.transactions = transactions
        self.accounts = accounts
        self.rules = rules
        self.valueSnapshots = valueSnapshots
    }

    func execute() throws -> Output {
        let links = BrokerageContribution.ruleLinks(
            transactions: try transactions.fetchAll(filter: TransactionFilter()),
            rules: try rules.fetchActive(),
            accounts: try accounts.fetchAll(),
            valueSnapshots: try valueSnapshots.fetchAll())
        try transactions.saveAll(links.flatMap { [$0.outflow, $0.leg] })
        return Output(linked: links.count)
    }
}

import Foundation

// MARK: - BrokerageContribution
// Money moved from a bank into a market-valued account — e.g. Chase → a
// Fidelity brokerage linked through Plaid Investments.
//
// The bank side arrives as an ordinary outflow. The brokerage side never
// arrives at all: an investments-only Item carries no transactions, so there
// is no second leg to pair with, and the outflow counts as spending.
//
// Cedar records the arrival itself — a *contribution leg*: a +amount row in
// the brokerage, paired with the outflow as a manual transfer. Pairing drops
// both legs out of spending and income. The leg never moves the brokerage's
// balance, which is its latest market value (`AccountBalanceCalculator`); it
// only marks money going in, which is also what lets net-worth history walk
// the account back before its first snapshot.
//
// A contribution leg has no life of its own: it is deleted (never left
// behind unpaired) whenever its outflow is unmarked, deleted, or removed by
// the bank, and it follows the outflow's amount and date.
//
// Shared by `MarkTransferToAccountUseCase` (by hand), `ApplyTransferRulesUseCase`
// (a rule's "Transfer to account" action, on save) and `PlaidSyncEngine` (the
// same rules, every sync).

enum BrokerageContribution {

    /// `Transaction.importSource` of a contribution leg.
    static let importSource = "contribution"

    static func isLeg(_ transaction: Transaction) -> Bool {
        transaction.importSource == importSource
    }

    /// Accounts that can receive a contribution: market-valued ones — any
    /// account with a value snapshot. A ledger account is excluded on
    /// purpose: its own feed records arrivals, so a second leg would count
    /// the money twice.
    static func destinations(
        accounts: [Account],
        valueSnapshots: [AccountValueSnapshot]
    ) -> [Account] {
        let marketValued = Set(valueSnapshots.map(\.accountId))
        return accounts
            .filter { marketValued.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Pairs `outflow` with a new contribution leg in `destination`.
    /// Returns both rows for the caller to save. Throws when the shape is
    /// wrong: not an outflow, already a transfer, same account, or a
    /// different currency (a cross-currency move has two real amounts —
    /// Cedar can't invent the arriving one).
    static func link(
        _ outflow: Transaction,
        into destination: Account,
        from source: Account?
    ) throws -> (outflow: Transaction, leg: Transaction) {
        guard outflow.amount < 0 else {
            throw AppError.validationFailed("Only money leaving an account can be recorded as a transfer into another.")
        }
        guard outflow.transferPairId == nil else {
            throw AppError.validationFailed("This transaction is already part of a transfer.")
        }
        guard outflow.accountId != destination.id else {
            throw AppError.validationFailed("Pick a different account to transfer into.")
        }
        if let source, source.currency != destination.currency {
            throw AppError.validationFailed(
                "\(source.name) is in \(source.currency) and \(destination.name) is in \(destination.currency). Cedar can only record a transfer between accounts in the same currency.")
        }

        // Derived from the outflow, so a "transfer to account" rule that runs
        // on two devices records one leg, not two (see StableID).
        let pairId = StableID.contributionPair(outflowId: outflow.id)
        var paired = outflow
        paired.transferPairId = pairId
        paired.transferSource = .manual
        // A transfer is not spending: an auto-set category comes off, and the
        // row leaves the review queue. A category the user chose stays.
        if paired.categoryId != nil, paired.categorySource != .manual {
            paired.categoryId = nil
            paired.categorySource = nil
        }
        paired.needsReview = false

        let leg = Transaction(
            id: StableID.contributionLeg(outflowId: outflow.id),
            createdAt: Date(),
            accountId: destination.id,
            amount: -outflow.amount,
            date: outflow.date,
            merchant: source.map { "Transfer from \($0.name)" } ?? "Transfer",
            transferPairId: pairId,
            importSource: importSource,
            transferSource: .manual
        )
        return (paired, leg)
    }

    /// The destination of the first active "Transfer to account" rule (in
    /// priority order) that matches `transaction`, among `destinationIds`.
    /// A rule pointing at an account that is no longer market-valued is
    /// skipped, not an error.
    static func ruleDestination(
        for transaction: Transaction,
        rules: [Rule],
        destinationIds: Set<UUID>
    ) -> UUID? {
        for rule in rules.sorted(by: { $0.priority < $1.priority }) where rule.isActive {
            guard case .transferToAccount(let accountId) = rule.action,
                  destinationIds.contains(accountId),
                  accountId != transaction.accountId,
                  RuleEngine.matches(rule.condition, transaction: transaction)
            else { continue }
            return accountId
        }
        return nil
    }

    /// Every contribution the active transfer rules call for: unpaired
    /// outflows (not themselves contribution legs) matched by a rule whose
    /// destination can take them. Idempotent — a linked outflow is paired, so
    /// a second pass finds nothing. Same-currency failures are skipped
    /// silently; the rule simply doesn't apply to that row.
    static func ruleLinks(
        transactions: [Transaction],
        rules: [Rule],
        accounts: [Account],
        valueSnapshots: [AccountValueSnapshot]
    ) -> [(outflow: Transaction, leg: Transaction)] {
        let hasTransferRule = rules.contains {
            if case .transferToAccount = $0.action { return $0.isActive }
            return false
        }
        guard hasTransferRule else { return [] }

        let accountsById = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let destinationIds = Set(destinations(accounts: accounts, valueSnapshots: valueSnapshots).map(\.id))
        guard !destinationIds.isEmpty else { return [] }

        return transactions.compactMap { txn in
            guard txn.amount < 0, txn.transferPairId == nil, !isLeg(txn),
                  let destinationId = ruleDestination(for: txn, rules: rules, destinationIds: destinationIds),
                  let destination = accountsById[destinationId]
            else { return nil }
            return try? link(txn, into: destination, from: accountsById[txn.accountId])
        }
    }

    /// A contribution leg brought back in line with its outflow — the bank
    /// can restate a pending amount or date when it posts. `nil` when the leg
    /// already matches.
    static func refreshed(_ leg: Transaction, following outflow: Transaction) -> Transaction? {
        guard leg.amount != -outflow.amount || leg.date != outflow.date else { return nil }
        var updated = leg
        updated.amount = -outflow.amount
        updated.date = outflow.date
        return updated
    }
}

import Foundation

/// Deletes an account along with every transaction that belonged to it.
///
/// The transactions are removed first so the account never becomes orphaned
/// state for downstream readers. If a deleted account had transfer txs, the
/// partner txs on the *other* account are also removed — otherwise the
/// surviving side would be a one-legged transfer that mis-states the other
/// account's balance. The exception is a transfer into a brokerage (see
/// `BrokerageContribution`): deleting the brokerage drops only its synthetic
/// contribution legs, and the bank outflows they completed are un-paired —
/// they are real transactions in an account that still exists.
///
/// Callers should confirm with the user beforehand: pre-fetch the
/// transaction count via the repository and surface it in the UI.
struct DeleteAccountUseCase {

    struct Input {
        var id: UUID
    }

    private let accounts: AccountRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol

    init(accounts: AccountRepositoryProtocol, transactions: TransactionRepositoryProtocol) {
        self.accounts = accounts
        self.transactions = transactions
    }

    func execute(_ input: Input) throws {
        guard try accounts.fetch(id: input.id) != nil else {
            throw AppError.notFound
        }

        let existing = try transactions.fetchAll(filter: TransactionFilter(accountId: input.id))

        // Remove the partner leg of every transfer pair this account was
        // part of. The own-account legs disappear in the bulk delete below.
        for leg in existing {
            guard let pairId = leg.transferPairId else { continue }
            let partners = try transactions.fetchTransfer(pairId: pairId)
                .filter { $0.accountId != input.id }
            for var partner in partners {
                if BrokerageContribution.isLeg(leg) {
                    partner.transferPairId = nil
                    partner.transferSource = nil
                    try transactions.save(partner)
                } else {
                    try transactions.delete(id: partner.id)
                }
            }
        }

        try transactions.deleteAll(accountId: input.id)
        try accounts.delete(id: input.id)
    }
}

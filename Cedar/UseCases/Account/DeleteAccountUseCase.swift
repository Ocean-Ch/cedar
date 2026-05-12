import Foundation

/// Deletes an account along with every transaction that belonged to it.
///
/// The transactions are removed first so the account never becomes orphaned
/// state for downstream readers. If a deleted account had transfer txs, the
/// partner txs on the *other* account are also removed — otherwise the
/// surviving side would be a one-legged transfer that mis-states the other
/// account's balance.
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
        let partnerIds = try existing
            .compactMap(\.transferPairId)
            .flatMap { pairId in
                try transactions.fetchTransfer(pairId: pairId)
                    .filter { $0.accountId != input.id }
                    .map(\.id)
            }
        for partnerId in partnerIds {
            try transactions.delete(id: partnerId)
        }

        try transactions.deleteAll(accountId: input.id)
        try accounts.delete(id: input.id)
    }
}

import Foundation

/// Removes the transfer link from a transaction and its partner leg(s), so they
/// count as normal spending / income again. Reverses `MarkTransferUseCase` — or
/// an automatically-detected pairing the user disagrees with.
struct UnmarkTransferUseCase {

    struct Input {
        var id: UUID
    }

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    func execute(_ input: Input) throws {
        guard let transaction = try transactions.fetch(id: input.id) else {
            throw AppError.notFound
        }
        guard let pairId = transaction.transferPairId else { return }  // not a transfer — no-op
        let cleared = try transactions.fetchTransfer(pairId: pairId).map { leg -> Transaction in
            var updated = leg
            updated.transferPairId = nil
            updated.transferSource = nil
            return updated
        }
        try transactions.saveAll(cleared)
    }
}

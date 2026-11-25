import Foundation

/// Deletes a transaction. If it is part of a transfer pair, both legs are deleted
/// — except a transfer into a brokerage (see `BrokerageContribution`): deleting
/// its contribution leg only undoes the transfer, because the outflow is a real
/// bank row. Deleting the outflow takes the contribution leg with it.
struct DeleteTransactionUseCase {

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
        if let pairId = transaction.transferPairId, BrokerageContribution.isLeg(transaction) {
            try transactions.delete(id: transaction.id)
            for var leg in try transactions.fetchTransfer(pairId: pairId) {
                leg.transferPairId = nil
                leg.transferSource = nil
                try transactions.save(leg)
            }
        } else if let pairId = transaction.transferPairId {
            let pair = try transactions.fetchTransfer(pairId: pairId)
            for leg in pair {
                try transactions.delete(id: leg.id)
            }
        } else {
            try transactions.delete(id: input.id)
        }
    }
}

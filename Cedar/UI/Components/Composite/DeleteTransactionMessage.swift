import Foundation

/// The confirm text before deleting a transaction, matching what
/// `DeleteTransactionUseCase` will actually remove.
enum DeleteTransactionMessage {
    static func text(for txn: Transaction) -> String {
        if BrokerageContribution.isLeg(txn) {
            return "This removes the deposit Cedar recorded here. The payment from your bank stays, and counts as spending again."
        }
        if txn.transferPairId != nil {
            return "“\(txn.merchant)” and its paired leg will both be permanently removed."
        }
        return "\(txn.merchant) will be permanently removed."
    }
}

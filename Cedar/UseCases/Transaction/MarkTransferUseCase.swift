import Foundation

/// Links two *existing* transactions as a transfer by stamping both with a
/// shared `transferPairId`.
///
/// Unlike `CreateTransferUseCase` (which creates two new single-currency legs),
/// this pairs already-imported rows whose amounts may differ — e.g. a
/// cross-currency Wise move where −$4,980 USD out ≠ +C$6,900 CAD in — which the
/// automatic equal-magnitude matcher in `PlaidSyncEngine` can't detect. Paired
/// transfers drop out of spending / income reports.
struct MarkTransferUseCase {

    struct Input {
        var firstId: UUID
        var secondId: UUID
    }

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    func execute(_ input: Input) throws {
        guard input.firstId != input.secondId else {
            throw AppError.validationFailed("Pick two different transactions.")
        }
        guard var first = try transactions.fetch(id: input.firstId),
              var second = try transactions.fetch(id: input.secondId) else {
            throw AppError.notFound
        }
        guard first.transferPairId == nil, second.transferPairId == nil else {
            throw AppError.validationFailed("One of these is already part of a transfer.")
        }
        guard first.accountId != second.accountId else {
            throw AppError.validationFailed("A transfer must move between two different accounts.")
        }
        // A transfer is money leaving one account and arriving in another —
        // exactly one outgoing (negative) and one incoming (positive) leg.
        guard (first.amount < 0) != (second.amount < 0) else {
            throw AppError.validationFailed("A transfer needs one outgoing and one incoming transaction.")
        }

        let pairId = UUID()
        first.transferPairId = pairId
        second.transferPairId = pairId
        // Direct user intent: the sync's reconcile pass never unlinks a
        // manual pair, however much it resembles an automatic match.
        first.transferSource = .manual
        second.transferSource = .manual
        try transactions.saveAll([first, second])
    }
}

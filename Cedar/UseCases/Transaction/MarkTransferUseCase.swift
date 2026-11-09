import Foundation

/// Links two *existing* transactions as a transfer by stamping both with a
/// shared `transferPairId`.
///
/// Unlike `CreateTransferUseCase` (which creates two new single-currency legs),
/// this pairs already-imported rows whose amounts may differ — e.g. a
/// cross-currency Wise move where −$4,980 USD out ≠ +C$6,900 CAD in — which the
/// automatic equal-magnitude matcher in `PlaidSyncEngine` can't detect. Paired
/// transfers drop out of spending / income reports.
///
/// Also pairs a **reversal** within one account: a charge and the equal,
/// opposite entry that undoes it — e.g. a card payment the bank returned
/// (+$1,700 "MOBILE PAYMENT", then −$1,700 "RETURNED CHECK"). Nothing moved,
/// so neither leg should count. Same-account legs must match in magnitude
/// exactly; anything else is two unrelated rows, not a reversal.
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
        // A transfer is money leaving one account and arriving in another —
        // exactly one outgoing (negative) and one incoming (positive) leg.
        guard (first.amount < 0) != (second.amount < 0) else {
            throw AppError.validationFailed("A transfer needs one outgoing and one incoming transaction.")
        }
        if first.accountId == second.accountId {
            guard Self.isReversal(first, second) else {
                throw AppError.validationFailed(
                    "Two transactions in the same account can only be paired when one exactly reverses the other (equal and opposite amounts).")
            }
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

    /// Two rows in the same account that cancel out exactly — the only
    /// same-account shape that may be paired. Shared with the UI's candidate
    /// picker so it offers exactly what this use case accepts.
    static func isReversal(_ a: Transaction, _ b: Transaction) -> Bool {
        a.accountId == b.accountId && a.amount + b.amount == 0 && a.amount != 0
    }
}

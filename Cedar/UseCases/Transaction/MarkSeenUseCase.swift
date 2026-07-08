import Foundation

/// Acknowledges uncategorized transactions from the review UI: clears
/// `needsReview` (the "unseen" flag) without categorizing, moving the row
/// from the queue's New bucket to Seen. For transactions that are
/// legitimately nothing to budget — a one-off reimbursement, a fee reversal —
/// where "pick a category" would be an answer to the wrong question.
///
/// Accepts a batch so "Mark all as seen" is one call. A seen row can still be
/// categorized later — by the user, or by a backfill pass once a matching
/// rule exists (the pipeline preserves the seen flag on no-match). Rows that
/// are already seen are skipped, not errored, so bulk calls over a list that
/// changed underneath are safe.
struct MarkSeenUseCase {

    struct Input {
        var ids: [UUID]
    }

    struct Output: Equatable {
        /// Rows whose unseen flag this run cleared.
        var marked: Int
    }

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    @discardableResult
    func execute(_ input: Input) throws -> Output {
        var marked = 0
        for id in input.ids {
            guard var transaction = try transactions.fetch(id: id),
                  transaction.needsReview
            else { continue }

            transaction.needsReview = false
            try transactions.save(transaction)
            marked += 1
        }
        return Output(marked: marked)
    }
}

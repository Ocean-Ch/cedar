import Foundation

/// Updates mutable fields on an existing transaction.
struct UpdateTransactionUseCase {

    struct Input {
        var id: UUID
        var amount: Decimal?
        var date: Date?
        var merchant: String?
        var note: String?
        var categoryId: UUID?
        /// Explicitly uncategorize (a nil `categoryId` means "no change", so
        /// clearing needs its own signal). The row re-enters the review queue,
        /// mirroring what delete-category does to orphaned transactions.
        var clearCategory: Bool = false
        var tagIds: [UUID]?
        var receiptImagePath: String?
        var isRecurring: Bool?
        var recurrenceRule: String?
    }

    private let transactions: TransactionRepositoryProtocol
    private let tags: TagRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol, tags: TagRepositoryProtocol) {
        self.transactions = transactions
        self.tags = tags
    }

    func execute(_ input: Input) throws -> Transaction {
        guard var transaction = try transactions.fetch(id: input.id) else {
            throw AppError.notFound
        }
        if let amount = input.amount {
            guard amount != 0 else {
                throw AppError.validationFailed("Amount cannot be zero")
            }
            transaction.amount = amount
        }
        if let date = input.date {
            transaction.date = date
        }
        if let merchant = input.merchant {
            guard !merchant.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw AppError.validationFailed("Merchant name cannot be empty")
            }
            transaction.merchant = merchant
        }
        if let note = input.note {
            transaction.note = note
        }
        if input.clearCategory {
            guard input.categoryId == nil else {
                throw AppError.validationFailed("Cannot both set and clear the category")
            }
            transaction.categoryId = nil
            transaction.categorySource = nil
            transaction.needsReview = true
        } else if let categoryId = input.categoryId {
            transaction.categoryId = categoryId
            // A user-chosen category is direct intent: it outranks every auto
            // layer and resolves any pending review.
            transaction.categorySource = .manual
            transaction.needsReview = false
        }
        if let receiptImagePath = input.receiptImagePath {
            transaction.receiptImagePath = receiptImagePath
        }
        if let isRecurring = input.isRecurring {
            transaction.isRecurring = isRecurring
        }
        if let recurrenceRule = input.recurrenceRule {
            transaction.recurrenceRule = recurrenceRule
        }
        let finalIsRecurring = transaction.isRecurring
        if finalIsRecurring && (transaction.recurrenceRule == nil || transaction.recurrenceRule!.isEmpty) {
            throw AppError.validationFailed("A recurrence rule is required when isRecurring is true")
        }

        try transactions.save(transaction)
        if let tagIds = input.tagIds {
            try tags.setTags(tagIds, for: transaction.id)
        }
        return transaction
    }
}

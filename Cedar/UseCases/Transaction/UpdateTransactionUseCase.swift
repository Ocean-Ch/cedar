import Foundation

/// Updates mutable fields on an existing transaction.
struct UpdateTransactionUseCase {

    struct Input {
        var id: UUID
        /// Signed. Denominated in `currency` when that is set, otherwise in
        /// the account's own currency.
        var amount: Decimal?
        /// ISO code `amount` is denominated in — converted into the account's
        /// currency on save, preserving the entered figure as the row's
        /// original denomination (see `CurrencyDenomination`). Only
        /// meaningful alongside `amount`; a re-authored amount without a
        /// currency clears any previous original denomination.
        var currency: String? = nil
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
    private let accounts: AccountRepositoryProtocol
    private let tags: TagRepositoryProtocol

    init(
        transactions: TransactionRepositoryProtocol,
        accounts: AccountRepositoryProtocol,
        tags: TagRepositoryProtocol
    ) {
        self.transactions = transactions
        self.accounts = accounts
        self.tags = tags
    }

    func execute(_ input: Input) throws -> Transaction {
        guard var transaction = try transactions.fetch(id: input.id) else {
            throw AppError.notFound
        }
        if input.currency != nil && input.amount == nil {
            throw AppError.validationFailed("currency requires an amount to apply to")
        }
        if let amount = input.amount {
            guard amount != 0 else {
                throw AppError.validationFailed("Amount cannot be zero")
            }
            guard let account = try accounts.fetch(id: transaction.accountId) else {
                throw AppError.notFound
            }
            let denomination = try CurrencyDenomination.resolve(
                amount: amount, currency: input.currency, account: account)
            transaction.amount = denomination.amount
            // A re-authored amount replaces the row's denomination story
            // wholesale — clearing any previous original when the new entry
            // is in the account's own currency.
            transaction.originalAmount = denomination.originalAmount
            transaction.originalCurrency = denomination.originalCurrency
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

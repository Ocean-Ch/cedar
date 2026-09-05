import Foundation

/// Creates a single transaction after validating inputs.
struct CreateTransactionUseCase {

    struct Input {
        var accountId: UUID
        /// Signed. Denominated in `currency` when that is set, otherwise in
        /// the account's own currency.
        var amount: Decimal
        var date: Date
        var merchant: String
        var note: String?
        var categoryId: UUID?
        var tagIds: [UUID]
        var receiptImagePath: String?
        var isRecurring: Bool
        var recurrenceRule: String?
        /// ISO code the amount is denominated in. When it differs from the
        /// account's currency, the amount is converted at the current cached
        /// rate and the entered figure is preserved as the row's original
        /// denomination. Nil (or equal to the account's currency) is a no-op.
        var currency: String? = nil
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
        guard !input.merchant.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Merchant name cannot be empty")
        }
        guard input.amount != 0 else {
            throw AppError.validationFailed("Amount cannot be zero")
        }
        if input.isRecurring && (input.recurrenceRule == nil || input.recurrenceRule!.isEmpty) {
            throw AppError.validationFailed("A recurrence rule is required when isRecurring is true")
        }
        guard let account = try accounts.fetch(id: input.accountId) else {
            throw AppError.validationFailed("No account with id \(input.accountId)")
        }

        let denomination = try CurrencyDenomination.resolve(
            amount: input.amount, currency: input.currency, account: account)

        let transaction = Transaction(
            id: UUID(),
            createdAt: Date(),
            accountId: input.accountId,
            amount: denomination.amount,
            date: input.date,
            merchant: input.merchant,
            note: input.note,
            categoryId: input.categoryId,
            receiptImagePath: input.receiptImagePath,
            isRecurring: input.isRecurring,
            recurrenceRule: input.recurrenceRule,
            transferPairId: nil,
            isPending: false,
            categorySource: input.categoryId != nil ? .manual : nil,
            originalAmount: denomination.originalAmount,
            originalCurrency: denomination.originalCurrency
        )

        try transactions.save(transaction)
        // Tags live in their own join table, so they need a second write —
        // the same one UpdateTransactionUseCase makes.
        if !input.tagIds.isEmpty {
            try tags.setTags(input.tagIds, for: transaction.id)
        }
        return transaction
    }
}

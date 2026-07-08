import Foundation

/// Creates a single transaction after validating inputs.
struct CreateTransactionUseCase {

    struct Input {
        var accountId: UUID
        var amount: Decimal
        var date: Date
        var merchant: String
        var note: String?
        var categoryId: UUID?
        var tagIds: [UUID]
        var receiptImagePath: String?
        var isRecurring: Bool
        var recurrenceRule: String?
    }

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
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

        let transaction = Transaction(
            id: UUID(),
            createdAt: Date(),
            accountId: input.accountId,
            amount: input.amount,
            date: input.date,
            merchant: input.merchant,
            note: input.note,
            categoryId: input.categoryId,
            receiptImagePath: input.receiptImagePath,
            isRecurring: input.isRecurring,
            recurrenceRule: input.recurrenceRule,
            transferPairId: nil,
            isPending: false,
            categorySource: input.categoryId != nil ? .manual : nil
        )

        try transactions.save(transaction)
        return transaction
    }
}

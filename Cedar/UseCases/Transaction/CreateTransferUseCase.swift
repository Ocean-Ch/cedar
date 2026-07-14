import Foundation

/// Creates two linked transactions representing a transfer between accounts.
struct CreateTransferUseCase {

    struct Input {
        var fromAccountId: UUID
        var toAccountId: UUID
        var amount: Decimal
        var date: Date
        var note: String?
    }

    struct Output {
        var debit: Transaction
        var credit: Transaction
    }

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    func execute(_ input: Input) throws -> Output {
        guard input.amount > 0 else {
            throw AppError.validationFailed("Transfer amount must be positive")
        }
        guard input.fromAccountId != input.toAccountId else {
            throw AppError.validationFailed("Cannot transfer between the same account")
        }

        let pairId = UUID()
        let debit = Transaction(
            id: UUID(),
            createdAt: Date(),
            accountId: input.fromAccountId,
            amount: -input.amount,
            date: input.date,
            merchant: "Transfer",
            note: input.note,
            categoryId: nil,
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil,
            transferPairId: pairId,
            isPending: false,
            transferSource: .manual
        )
        let credit = Transaction(
            id: UUID(),
            createdAt: Date(),
            accountId: input.toAccountId,
            amount: input.amount,
            date: input.date,
            merchant: "Transfer",
            note: input.note,
            categoryId: nil,
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil,
            transferPairId: pairId,
            isPending: false,
            transferSource: .manual
        )

        try transactions.saveAll([debit, credit])
        return Output(debit: debit, credit: credit)
    }
}

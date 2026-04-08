import Foundation

/// Imports transactions from CSV data, applying auto-categorization rules to each row.
struct ImportTransactionsUseCase {

    struct Input {
        var csvData: Data
        var accountId: UUID
    }

    struct ImportError {
        var row: Int
        var reason: String
    }

    struct Output {
        var imported: Int
        var skipped: Int
        var errors: [ImportError]
    }

    private let transactions: TransactionRepositoryProtocol
    private let rules: RuleRepositoryProtocol
    private let tags: TagRepositoryProtocol

    init(
        transactions: TransactionRepositoryProtocol,
        rules: RuleRepositoryProtocol,
        tags: TagRepositoryProtocol
    ) {
        self.transactions = transactions
        self.rules = rules
        self.tags = tags
    }

    func execute(_ input: Input) throws -> Output {
        let parsedRows = CSVParser.parse(input.csvData)
        let activeRules = try rules.fetchActive()

        var imported = 0
        var skipped = 0
        var errors: [ImportError] = []
        var toSave: [Transaction] = []
        var tagAssignments: [(transactionId: UUID, tagIds: [UUID])] = []

        for (index, result) in parsedRows.enumerated() {
            switch result {
            case .failure(let parseError):
                errors.append(ImportError(row: index + 1, reason: parseError.reason))
                skipped += 1
            case .success(let row):
                var transaction = Transaction(
                    id: UUID(),
                    createdAt: Date(),
                    accountId: input.accountId,
                    amount: row.amount,
                    date: row.date,
                    merchant: row.merchant,
                    note: row.note,
                    categoryId: nil,
                    receiptImagePath: nil,
                    isRecurring: false,
                    recurrenceRule: nil,
                    transferPairId: nil,
                    isPending: false
                )
                let (modified, addedTagIds) = RuleEngine.apply(activeRules, to: transaction)
                transaction = modified
                toSave.append(transaction)
                if !addedTagIds.isEmpty {
                    tagAssignments.append((transactionId: transaction.id, tagIds: addedTagIds))
                }
                imported += 1
            }
        }

        try transactions.saveAll(toSave)
        for assignment in tagAssignments {
            try tags.setTags(assignment.tagIds, for: assignment.transactionId)
        }

        return Output(imported: imported, skipped: skipped, errors: errors)
    }
}

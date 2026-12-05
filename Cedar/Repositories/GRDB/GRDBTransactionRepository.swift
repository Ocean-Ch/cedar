import Foundation
import GRDB

// GRDB conformances live here — the domain model itself stays clean.
extension Transaction: FetchableRecord, PersistableRecord {
    static let databaseTableName = "transaction"

    enum Columns {
        static let id = Column("id")
        static let createdAt = Column("createdAt")
        static let accountId = Column("accountId")
        static let amount = Column("amount")
        static let date = Column("date")
        static let merchant = Column("merchant")
        static let note = Column("note")
        static let categoryId = Column("categoryId")
        static let receiptImagePath = Column("receiptImagePath")
        static let isRecurring = Column("isRecurring")
        static let recurrenceRule = Column("recurrenceRule")
        static let transferPairId = Column("transferPairId")
        static let isPending = Column("isPending")
        static let plaidTransactionId = Column("plaidTransactionId")
        static let importSource = Column("importSource")
        static let needsReview = Column("needsReview")
        static let plaidCategory = Column("plaidCategory")
        static let categorySource = Column("categorySource")
        static let transferSource = Column("transferSource")
        static let originalAmount = Column("originalAmount")
        static let originalCurrency = Column("originalCurrency")
    }

    init(row: Row) throws {
        let id = UUID(uuidString: row["id"])!
        let createdAt: Date = row["createdAt"]
        let accountId = UUID(uuidString: row["accountId"])!
        let amountString: String = row["amount"]
        let amount = Decimal(string: amountString) ?? 0
        let date: Date = row["date"]
        let merchant: String = row["merchant"]
        let note: String? = row["note"]
        let categoryId = (row["categoryId"] as String?).flatMap(UUID.init(uuidString:))
        let receiptImagePath: String? = row["receiptImagePath"]
        let isRecurring: Bool = row["isRecurring"]
        let recurrenceRule: String? = row["recurrenceRule"]
        let transferPairId = (row["transferPairId"] as String?).flatMap(UUID.init(uuidString:))
        let isPending: Bool = row["isPending"]
        let plaidTransactionId: String? = row["plaidTransactionId"]
        let importSource: String? = row["importSource"]
        let needsReview: Bool = row["needsReview"]
        let plaidCategory: String? = row["plaidCategory"]
        let categorySource = (row["categorySource"] as String?).flatMap(CategorySource.init(rawValue:))
        let transferSource = (row["transferSource"] as String?).flatMap(TransferSource.init(rawValue:))
        let originalAmount = (row["originalAmount"] as String?).flatMap { Decimal(string: $0) }
        let originalCurrency: String? = row["originalCurrency"]

        self.init(
            id: id,
            createdAt: createdAt,
            accountId: accountId,
            amount: amount,
            date: date,
            merchant: merchant,
            note: note,
            categoryId: categoryId,
            receiptImagePath: receiptImagePath,
            isRecurring: isRecurring,
            recurrenceRule: recurrenceRule,
            transferPairId: transferPairId,
            isPending: isPending,
            plaidTransactionId: plaidTransactionId,
            importSource: importSource,
            needsReview: needsReview,
            plaidCategory: plaidCategory,
            categorySource: categorySource,
            transferSource: transferSource,
            originalAmount: originalAmount,
            originalCurrency: originalCurrency
        )
    }

    func encode(to container: inout PersistenceContainer) throws {
        container["id"] = id.uuidString
        container["createdAt"] = createdAt
        container["accountId"] = accountId.uuidString
        container["amount"] = "\(amount)"
        container["date"] = date
        container["merchant"] = merchant
        container["note"] = note
        container["categoryId"] = categoryId?.uuidString
        container["receiptImagePath"] = receiptImagePath
        container["isRecurring"] = isRecurring
        container["recurrenceRule"] = recurrenceRule
        container["transferPairId"] = transferPairId?.uuidString
        container["isPending"] = isPending
        container["plaidTransactionId"] = plaidTransactionId
        container["importSource"] = importSource
        container["needsReview"] = needsReview
        container["plaidCategory"] = plaidCategory
        container["categorySource"] = categorySource?.rawValue
        container["transferSource"] = transferSource?.rawValue
        container["originalAmount"] = originalAmount.map { "\($0)" }
        container["originalCurrency"] = originalCurrency
    }
}

/// GRDB-backed implementation of TransactionRepositoryProtocol.
class GRDBTransactionRepository: TransactionRepositoryProtocol {
    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func fetchAll(filter: TransactionFilter) throws -> [Transaction] {
        do {
            return try db.queue.read { dbConn in
                var request = Transaction.all()
                if let accountId = filter.accountId {
                    request = request.filter(Transaction.Columns.accountId == accountId.uuidString)
                }
                if let categoryId = filter.categoryId {
                    request = request.filter(Transaction.Columns.categoryId == categoryId.uuidString)
                }
                if let isPending = filter.isPending {
                    request = request.filter(Transaction.Columns.isPending == isPending)
                }
                if let isRecurring = filter.isRecurring {
                    request = request.filter(Transaction.Columns.isRecurring == isRecurring)
                }
                if let needsReview = filter.needsReview {
                    request = request.filter(Transaction.Columns.needsReview == needsReview)
                }
                if let isUncategorized = filter.isUncategorized {
                    request = isUncategorized
                        ? request.filter(Transaction.Columns.categoryId == nil)
                        : request.filter(Transaction.Columns.categoryId != nil)
                }
                if let interval = filter.interval {
                    request = request
                        .filter(Transaction.Columns.date >= interval.start)
                        .filter(Transaction.Columns.date <= interval.end)
                }
                if let searchText = filter.searchText, !searchText.isEmpty {
                    // LIKE is case-insensitive for ASCII; escape its wildcards
                    // so a literal "%" or "_" in the query matches itself.
                    let escaped = searchText
                        .replacingOccurrences(of: "\\", with: "\\\\")
                        .replacingOccurrences(of: "%", with: "\\%")
                        .replacingOccurrences(of: "_", with: "\\_")
                    request = request.filter(
                        Transaction.Columns.merchant.like("%\(escaped)%", escape: "\\")
                    )
                }
                if let tagId = filter.tagId {
                    let tagged = try Row.fetchAll(
                        dbConn,
                        sql: "SELECT transactionId FROM transaction_tag WHERE tagId = ?",
                        arguments: [tagId.uuidString]
                    ).map { row -> String in row["transactionId"] }
                    request = request.filter(tagged.contains(Transaction.Columns.id))
                }
                // Default sort: most-recent date first, then most-recent insert
                // for ties on the same date. List screens (Dashboard "Recent
                // Activity", Transactions table) rely on this order.
                request = request
                    .order(Transaction.Columns.date.desc, Transaction.Columns.createdAt.desc)
                return try request.fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(id: UUID) throws -> Transaction? {
        do {
            return try db.queue.read { dbConn in
                try Transaction.filter(Transaction.Columns.id == id.uuidString).fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func save(_ transaction: Transaction) throws {
        do {
            _ = try db.queue.write { dbConn in
                try transaction.save(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func saveAll(_ transactions: [Transaction]) throws {
        do {
            _ = try db.queue.write { dbConn in
                for transaction in transactions {
                    try transaction.save(dbConn)
                }
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func delete(id: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try Transaction.filter(Transaction.Columns.id == id.uuidString).deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func wasDeleted(id: UUID) throws -> Bool {
        do {
            return try db.queue.read { dbConn in
                try Bool.fetchOne(dbConn, sql: "SELECT EXISTS (SELECT 1 FROM deleted_transaction WHERE id = ?)",
                                  arguments: [id.uuidString]) ?? false
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func forgetDeletion(id: UUID) throws {
        do {
            try db.queue.write { dbConn in
                try dbConn.execute(sql: "DELETE FROM deleted_transaction WHERE id = ?", arguments: [id.uuidString])
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func deleteAll(accountId: UUID) throws {
        do {
            _ = try db.queue.write { dbConn in
                try Transaction
                    .filter(Transaction.Columns.accountId == accountId.uuidString)
                    .deleteAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func sumSpending(categoryId: UUID, interval: DateInterval) throws -> Decimal {
        do {
            return try db.queue.read { dbConn in
                // Exclude matched internal transfers so a categorized transfer
                // leg never counts as budget spending — matches
                // GetSpendingByCategoryUseCase, which also filters them out.
                let rows = try Transaction
                    .filter(Transaction.Columns.categoryId == categoryId.uuidString)
                    .filter(Transaction.Columns.transferPairId == nil)
                    .filter(Transaction.Columns.date >= interval.start)
                    .filter(Transaction.Columns.date <= interval.end)
                    .fetchAll(dbConn)
                return rows.reduce(Decimal.zero) { sum, t in
                    t.amount < 0 ? sum + t.amount : sum
                }
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetchTransfer(pairId: UUID) throws -> [Transaction] {
        do {
            return try db.queue.read { dbConn in
                try Transaction.filter(Transaction.Columns.transferPairId == pairId.uuidString).fetchAll(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }

    func fetch(plaidTransactionId: String) throws -> Transaction? {
        do {
            return try db.queue.read { dbConn in
                try Transaction
                    .filter(Transaction.Columns.plaidTransactionId == plaidTransactionId)
                    .fetchOne(dbConn)
            }
        } catch {
            throw AppError.databaseError(error)
        }
    }
}

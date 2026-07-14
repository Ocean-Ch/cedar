import XCTest
@testable import Cedar

final class GRDBTransactionRepositoryTests: XCTestCase {

    private var db: AppDatabase!
    private var repository: GRDBTransactionRepository!

    override func setUp() {
        super.setUp()
        db = try! AppDatabase.makeInMemory()
        repository = GRDBTransactionRepository(db: db)
    }

    override func tearDown() {
        repository = nil
        db = nil
    }

    func test_save_andFetch_roundTrip() throws {
        let accountId = UUID()
        let transaction = Transaction(
            id: UUID(),
            createdAt: Date(),
            accountId: accountId,
            amount: Decimal(string: "-42.50")!,
            date: Date(),
            merchant: "Loblaws",
            note: "Weekly groceries",
            categoryId: UUID(),
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil,
            transferPairId: nil,
            isPending: false
        )

        try repository.save(transaction)

        let fetched = try repository.fetch(id: transaction.id)

        XCTAssertNotNil(fetched)
        XCTAssertEqual(fetched?.id, transaction.id)
        XCTAssertEqual(fetched?.accountId, transaction.accountId)
        XCTAssertEqual(fetched?.amount, transaction.amount)
        XCTAssertEqual(fetched?.merchant, transaction.merchant)
        XCTAssertEqual(fetched?.note, transaction.note)
        XCTAssertEqual(fetched?.categoryId, transaction.categoryId)
        XCTAssertEqual(fetched?.isRecurring, transaction.isRecurring)
        XCTAssertEqual(fetched?.isPending, transaction.isPending)
    }

    func test_fetchAll_withNoFilter_returnsAllTransactions() throws {
        let accountId = UUID()
        let t1 = makeTransaction(accountId: accountId, merchant: "Loblaws")
        let t2 = makeTransaction(accountId: accountId, merchant: "Netflix")

        try repository.save(t1)
        try repository.save(t2)

        let results = try repository.fetchAll(filter: TransactionFilter())

        XCTAssertEqual(results.count, 2)
    }

    func test_fetchAll_filteredByAccountId_returnsOnlyMatchingTransactions() throws {
        let accountA = UUID()
        let accountB = UUID()
        let t1 = makeTransaction(accountId: accountA, merchant: "Loblaws")
        let t2 = makeTransaction(accountId: accountB, merchant: "Netflix")

        try repository.save(t1)
        try repository.save(t2)

        let results = try repository.fetchAll(filter: TransactionFilter(accountId: accountA))

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].merchant, "Loblaws")
    }

    func test_delete_removesTransaction() throws {
        let transaction = makeTransaction(merchant: "Starbucks")
        try repository.save(transaction)

        try repository.delete(id: transaction.id)

        let fetched = try repository.fetch(id: transaction.id)
        XCTAssertNil(fetched)
    }

    func test_save_upserts_existingTransaction() throws {
        var transaction = makeTransaction(merchant: "Original")
        try repository.save(transaction)

        transaction.merchant = "Updated"
        try repository.save(transaction)

        let all = try repository.fetchAll(filter: TransactionFilter())
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].merchant, "Updated")
    }

    func test_fetchAll_filteredByIsUncategorized_partitionsByCategory() throws {
        let categorized = makeTransaction(merchant: "Loblaws", categoryId: UUID())
        let uncategorized = makeTransaction(merchant: "Unknown Merchant", categoryId: nil)
        try repository.save(categorized)
        try repository.save(uncategorized)

        let missing = try repository.fetchAll(filter: TransactionFilter(isUncategorized: true))
        XCTAssertEqual(missing.map(\.merchant), ["Unknown Merchant"])

        let present = try repository.fetchAll(filter: TransactionFilter(isUncategorized: false))
        XCTAssertEqual(present.map(\.merchant), ["Loblaws"])

        // nil → no constraint, so both come back.
        let all = try repository.fetchAll(filter: TransactionFilter(isUncategorized: nil))
        XCTAssertEqual(all.count, 2)
    }

    func test_fetchAll_filteredBySearchText_matchesMerchantSubstringCaseInsensitively() throws {
        try repository.save(makeTransaction(merchant: "Hudson Coffee Roasters"))
        try repository.save(makeTransaction(merchant: "Loblaws"))

        let results = try repository.fetchAll(filter: TransactionFilter(searchText: "coffee"))

        XCTAssertEqual(results.map(\.merchant), ["Hudson Coffee Roasters"])
    }

    func test_fetchAll_filteredBySearchText_treatsLikeWildcardsAsLiterals() throws {
        try repository.save(makeTransaction(merchant: "100% Juice Co"))
        try repository.save(makeTransaction(merchant: "100 Proof Distillery"))

        // "%" must match only the literal character, not act as a wildcard.
        let results = try repository.fetchAll(filter: TransactionFilter(searchText: "100%"))

        XCTAssertEqual(results.map(\.merchant), ["100% Juice Co"])
    }

    // MARK: - Helpers

    private func makeTransaction(
        accountId: UUID = UUID(),
        merchant: String = "Test Merchant",
        categoryId: UUID? = nil
    ) -> Transaction {
        Transaction(
            id: UUID(),
            createdAt: Date(),
            accountId: accountId,
            amount: Decimal(string: "-10.00")!,
            date: Date(),
            merchant: merchant,
            note: nil,
            categoryId: categoryId,
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil,
            transferPairId: nil,
            isPending: false
        )
    }
}

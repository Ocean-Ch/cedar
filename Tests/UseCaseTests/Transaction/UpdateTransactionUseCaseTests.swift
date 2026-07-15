import XCTest
@testable import Cedar

/// Coverage for the category set/clear paths — provenance stamping and the
/// review-flag transitions that hang off them — plus the entry-currency
/// re-authoring rules on amount edits.
final class UpdateTransactionUseCaseTests: XCTestCase {

    private var repo: MockTransactionRepository!
    private var accounts: MockAccountRepository!
    private var account: Account!
    private var update: UpdateTransactionUseCase!

    override func setUp() {
        super.setUp()
        repo = MockTransactionRepository()
        accounts = MockAccountRepository()
        account = Account(
            id: UUID(), createdAt: .now, name: "Chequing",
            type: .chequing, currency: "CAD", openingBalance: 0)
        try? accounts.save(account)
        update = UpdateTransactionUseCase(transactions: repo, accounts: accounts, tags: MockTagRepository())
    }

    override func tearDown() {
        repo = nil; accounts = nil; account = nil; update = nil
        CurrencyConverter.shared = CurrencyConverter(rates: [:])
        super.tearDown()
    }

    private func savedTxn(
        categoryId: UUID? = nil,
        categorySource: CategorySource? = nil,
        originalAmount: Decimal? = nil,
        originalCurrency: String? = nil
    ) -> Transaction {
        let txn = Transaction(
            id: UUID(), createdAt: Date(), accountId: account.id, amount: -10,
            date: Date(), merchant: "t",
            categoryId: categoryId, categorySource: categorySource,
            originalAmount: originalAmount, originalCurrency: originalCurrency)
        try! repo.save(txn)
        return txn
    }

    func test_setCategory_stampsManualAndResolvesReview() throws {
        let txn = savedTxn()
        let categoryId = UUID()

        let updated = try update.execute(.init(id: txn.id, categoryId: categoryId))

        XCTAssertEqual(updated.categoryId, categoryId)
        XCTAssertEqual(updated.categorySource, .manual)
        XCTAssertFalse(updated.needsReview)
    }

    func test_clearCategory_uncategorizesAndReentersReview() throws {
        let txn = savedTxn(categoryId: UUID(), categorySource: .manual)

        let updated = try update.execute(.init(id: txn.id, clearCategory: true))

        XCTAssertNil(updated.categoryId)
        XCTAssertNil(updated.categorySource)
        XCTAssertTrue(updated.needsReview, "an uncategorized row goes back to the review queue")
        XCTAssertEqual(try repo.fetch(id: txn.id)?.categoryId, nil, "the clear must persist")
    }

    func test_setAndClearTogether_isRejected() throws {
        let txn = savedTxn()
        XCTAssertThrowsError(
            try update.execute(.init(id: txn.id, categoryId: UUID(), clearCategory: true)))
    }

    // MARK: - Entry currency

    func test_amountInForeignCurrency_convertsAndKeepsOriginal() throws {
        CurrencyConverter.shared = CurrencyConverter(rates: ["CAD": Decimal(string: "1.35")!])
        let txn = savedTxn()

        let updated = try update.execute(
            .init(id: txn.id, amount: Decimal(string: "-993.18")!, currency: "USD"))

        XCTAssertEqual(updated.amount, Decimal(string: "-1340.79")!)
        XCTAssertEqual(updated.originalAmount, Decimal(string: "-993.18")!)
        XCTAssertEqual(updated.originalCurrency, "USD")
    }

    func test_reauthoredAmountInAccountCurrency_clearsOriginal() throws {
        let txn = savedTxn(
            originalAmount: Decimal(string: "-993.18")!, originalCurrency: "USD")

        let updated = try update.execute(.init(id: txn.id, amount: -1300))

        XCTAssertEqual(updated.amount, -1300)
        XCTAssertNil(updated.originalAmount, "a plain amount edit re-authors the denomination")
        XCTAssertNil(updated.originalCurrency)
    }

    func test_currencyWithoutAmount_isRejected() throws {
        let txn = savedTxn()
        XCTAssertThrowsError(try update.execute(.init(id: txn.id, currency: "USD"))) { error in
            guard case AppError.validationFailed = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
        }
    }
}

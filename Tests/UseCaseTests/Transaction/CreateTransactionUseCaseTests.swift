import XCTest
@testable import Cedar

final class CreateTransactionUseCaseTests: XCTestCase {

    private var mockRepo: MockTransactionRepository!
    private var mockAccounts: MockAccountRepository!
    private var mockTags: MockTagRepository!
    private var useCase: CreateTransactionUseCase!
    private var account: Account!

    override func setUp() {
        mockRepo = MockTransactionRepository()
        mockAccounts = MockAccountRepository()
        mockTags = MockTagRepository()
        account = Account(
            id: UUID(), createdAt: .now, name: "Chequing",
            type: .chequing, currency: "CAD", openingBalance: 0)
        try? mockAccounts.save(account)
        useCase = CreateTransactionUseCase(
            transactions: mockRepo, accounts: mockAccounts, tags: mockTags)
    }

    override func tearDown() {
        mockRepo = nil
        mockAccounts = nil
        mockTags = nil
        useCase = nil
        account = nil
        CurrencyConverter.shared = CurrencyConverter(rates: [:])
    }

    private func input(
        amount: Decimal,
        merchant: String = "Loblaws",
        isRecurring: Bool = false,
        recurrenceRule: String? = nil,
        currency: String? = nil,
        tagIds: [UUID] = []
    ) -> CreateTransactionUseCase.Input {
        .init(
            accountId: account.id,
            amount: amount,
            date: Date(),
            merchant: merchant,
            note: nil,
            categoryId: nil,
            tagIds: tagIds,
            receiptImagePath: nil,
            isRecurring: isRecurring,
            recurrenceRule: recurrenceRule,
            currency: currency
        )
    }

    func test_createTransaction_withTags_attachesThemToTheSavedRow() throws {
        let reimbursable = Tag(id: UUID(), createdAt: .now, name: "Reimbursable")
        try mockTags.save(reimbursable)

        let result = try useCase.execute(
            input(amount: Decimal(string: "-25.00")!, tagIds: [reimbursable.id]))

        XCTAssertEqual(try mockTags.fetchTags(for: result.id).map(\.id), [reimbursable.id])
    }

    func test_createTransaction_withNoTags_writesNoTagAssignment() throws {
        let result = try useCase.execute(input(amount: Decimal(string: "-25.00")!))

        XCTAssertTrue(try mockTags.fetchTags(for: result.id).isEmpty)
    }

    func test_createTransaction_withValidInput_savesAndReturnsTransaction() throws {
        let result = try useCase.execute(input(amount: Decimal(string: "-25.00")!))

        XCTAssertEqual(result.merchant, "Loblaws")
        XCTAssertEqual(result.amount, Decimal(string: "-25.00")!)
        XCTAssertNil(result.originalAmount)
        XCTAssertNil(result.originalCurrency)
        XCTAssertEqual(mockRepo.saved.count, 1)
        XCTAssertEqual(mockRepo.saved[0].id, result.id)
    }

    func test_createTransaction_withEmptyMerchant_throwsValidationError() {
        XCTAssertThrowsError(try useCase.execute(input(amount: Decimal(string: "-10.00")!, merchant: ""))) { error in
            guard case AppError.validationFailed(let message) = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
            XCTAssertTrue(message.lowercased().contains("merchant"))
        }
        XCTAssertEqual(mockRepo.saved.count, 0)
    }

    func test_createTransaction_withZeroAmount_throwsValidationError() {
        XCTAssertThrowsError(try useCase.execute(input(amount: 0))) { error in
            guard case AppError.validationFailed = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
        }
    }

    func test_createTransaction_recurringWithoutRule_throwsValidationError() {
        XCTAssertThrowsError(try useCase.execute(
            input(amount: Decimal(string: "-15.99")!, merchant: "Netflix", isRecurring: true)
        )) { error in
            guard case AppError.validationFailed = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
        }
    }

    func test_createTransaction_withUnknownAccount_throwsValidationError() {
        var bad = input(amount: Decimal(string: "-10.00")!)
        bad.accountId = UUID()
        XCTAssertThrowsError(try useCase.execute(bad)) { error in
            guard case AppError.validationFailed = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
        }
    }

    // MARK: - Entry currency

    func test_createTransaction_foreignCurrency_convertsAndKeepsOriginal() throws {
        // USD pivot: 1 USD = 1.35 CAD. −993.18 USD → −1340.79 CAD (cents).
        CurrencyConverter.shared = CurrencyConverter(rates: ["CAD": Decimal(string: "1.35")!])

        let result = try useCase.execute(
            input(amount: Decimal(string: "-993.18")!, currency: "usd"))

        XCTAssertEqual(result.amount, Decimal(string: "-1340.79")!, "converted into the account's CAD, rounded to cents")
        XCTAssertEqual(result.originalAmount, Decimal(string: "-993.18")!)
        XCTAssertEqual(result.originalCurrency, "USD", "code normalized to uppercase")
    }

    func test_createTransaction_sameCurrency_storesNoOriginal() throws {
        CurrencyConverter.shared = CurrencyConverter(rates: ["CAD": Decimal(string: "1.35")!])

        let result = try useCase.execute(
            input(amount: Decimal(string: "-25.00")!, currency: "CAD"))

        XCTAssertEqual(result.amount, Decimal(string: "-25.00")!)
        XCTAssertNil(result.originalAmount)
        XCTAssertNil(result.originalCurrency)
    }

    func test_createTransaction_foreignCurrencyWithoutRate_throwsValidationError() {
        CurrencyConverter.shared = CurrencyConverter(rates: [:])

        XCTAssertThrowsError(try useCase.execute(
            input(amount: Decimal(string: "-10.00")!, currency: "EUR")
        )) { error in
            guard case AppError.validationFailed(let message) = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
            XCTAssertTrue(message.contains("EUR"), "message names the missing pair")
        }
        XCTAssertEqual(mockRepo.saved.count, 0, "nothing stored when the rate is missing")
    }
}

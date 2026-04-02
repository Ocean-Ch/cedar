import XCTest
@testable import BudgetApp

final class CreateTransactionUseCaseTests: XCTestCase {

    private var mockRepo: MockTransactionRepository!
    private var useCase: CreateTransactionUseCase!

    override func setUp() {
        mockRepo = MockTransactionRepository()
        useCase = CreateTransactionUseCase(transactions: mockRepo)
    }

    override func tearDown() {
        mockRepo = nil
        useCase = nil
    }

    func test_createTransaction_withValidInput_savesAndReturnsTransaction() throws {
        let input = CreateTransactionUseCase.Input(
            accountId: UUID(),
            amount: Decimal(string: "-25.00")!,
            date: Date(),
            merchant: "Loblaws",
            note: nil,
            categoryId: nil,
            tagIds: [],
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil
        )

        let result = try useCase.execute(input)

        XCTAssertEqual(result.merchant, "Loblaws")
        XCTAssertEqual(result.amount, Decimal(string: "-25.00")!)
        XCTAssertEqual(mockRepo.saved.count, 1)
        XCTAssertEqual(mockRepo.saved[0].id, result.id)
    }

    func test_createTransaction_withEmptyMerchant_throwsValidationError() {
        let input = CreateTransactionUseCase.Input(
            accountId: UUID(),
            amount: Decimal(string: "-10.00")!,
            date: Date(),
            merchant: "",
            note: nil,
            categoryId: nil,
            tagIds: [],
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil
        )

        XCTAssertThrowsError(try useCase.execute(input)) { error in
            guard case AppError.validationFailed(let message) = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
            XCTAssertTrue(message.lowercased().contains("merchant"))
        }
        XCTAssertEqual(mockRepo.saved.count, 0)
    }

    func test_createTransaction_withZeroAmount_throwsValidationError() {
        let input = CreateTransactionUseCase.Input(
            accountId: UUID(),
            amount: 0,
            date: Date(),
            merchant: "Loblaws",
            note: nil,
            categoryId: nil,
            tagIds: [],
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil
        )

        XCTAssertThrowsError(try useCase.execute(input)) { error in
            guard case AppError.validationFailed = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
        }
    }

    func test_createTransaction_recurringWithoutRule_throwsValidationError() {
        let input = CreateTransactionUseCase.Input(
            accountId: UUID(),
            amount: Decimal(string: "-15.99")!,
            date: Date(),
            merchant: "Netflix",
            note: nil,
            categoryId: nil,
            tagIds: [],
            receiptImagePath: nil,
            isRecurring: true,
            recurrenceRule: nil
        )

        XCTAssertThrowsError(try useCase.execute(input)) { error in
            guard case AppError.validationFailed = error else {
                return XCTFail("Expected validationFailed, got \(error)")
            }
        }
    }
}

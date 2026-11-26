import XCTest
@testable import Cedar

/// Category totals are net: a refund (or a friend paying you back) filed
/// under the category it offsets takes money back off that category — in the
/// spending report and in budgets alike, so a category card, its budget and
/// its drill-in list agree.
@MainActor
final class CategoryNetTests: XCTestCase {

    private var container: DependencyContainer!
    private let checking = UUID()
    private var dining: CedarCategory!
    private var travel: CedarCategory!
    private var salary: CedarCategory!
    private var month: DateInterval!

    override func setUp() {
        super.setUp()
        container = DependencyContainer(db: try! AppDatabase.makeInMemory())
        try! container.accountRepo.save(
            Account(id: checking, createdAt: Date(), name: "Checking",
                    type: .chequing, currency: AppPreferences.displayCurrencyCode, openingBalance: 0))
        dining = CedarCategory(id: UUID(), createdAt: Date(), name: "Dining Out", color: "red",
                               icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense)
        travel = CedarCategory(id: UUID(), createdAt: Date(), name: "Travel", color: "blue",
                               icon: "airplane", parentCategoryId: nil, isSystem: false, kind: .expense)
        salary = CedarCategory(id: UUID(), createdAt: Date(), name: "Salary", color: "green",
                               icon: "banknote", parentCategoryId: nil, isSystem: false, kind: .income)
        for category in [dining!, travel!, salary!] { try! container.categoryRepo.save(category) }
        let now = Date()
        month = DateInterval(start: now.addingTimeInterval(-20 * 86_400), end: now.addingTimeInterval(86_400))
    }

    override func tearDown() {
        container = nil; dining = nil; travel = nil; salary = nil; month = nil
        super.tearDown()
    }

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    @discardableResult
    private func add(_ amount: String, _ category: CedarCategory?, daysAgo: Double = 2,
                     pairId: UUID? = nil) throws -> Transaction {
        let txn = Transaction(
            id: UUID(), createdAt: Date(), accountId: checking, amount: d(amount),
            date: Date().addingTimeInterval(-daysAgo * 86_400), merchant: "Row",
            categoryId: category?.id, transferPairId: pairId)
        try container.transactionRepo.save(txn)
        return txn
    }

    private func spending(_ kind: CategoryKind = .expense) throws -> [UUID: Decimal] {
        let rows = try container.getSpendingByCategory.execute(
            .init(interval: month, includeSubcategories: true, kind: kind))
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.category.id, $0.amount) })
    }

    // MARK: - Spending report

    func test_paybackOffsetsTheDinner() throws {
        try add("-423.90", dining)
        try add("43", dining)
        try add("86", dining)
        try add("111.66", dining)
        try add("112", dining)
        XCTAssertEqual(try spending()[dining.id], d("71.24"))
    }

    func test_fullyRefundedCategory_dropsOut_andDoesNotDiluteOthers() throws {
        try add("-200", travel)
        try add("250", travel)        // refund larger than the spend
        try add("-50", dining)
        let rows = try container.getSpendingByCategory.execute(
            .init(interval: month, includeSubcategories: true, kind: .expense))
        XCTAssertEqual(rows.map(\.category.id), [dining.id])
        XCTAssertEqual(rows.first?.percentOfTotal, 1)
    }

    func test_transfersNeverCount() throws {
        try add("-100", dining)
        try add("60", dining, pairId: UUID())
        XCTAssertEqual(try spending()[dining.id], 100)
    }

    func test_incomeNetsReversals_andExpenseRowsStayOut() throws {
        try add("5000", salary)
        try add("-200", salary)       // a clawback
        try add("-30", dining)
        let income = try spending(.income)
        XCTAssertEqual(income[salary.id], 4800)
        XCTAssertNil(income[dining.id])
    }

    func test_uncategorizedRows_areLeftOut() throws {
        try add("-80", nil)
        try add("-20", dining)
        XCTAssertEqual(try spending(), [dining.id: 20])
    }

    // MARK: - Budgets

    func test_budgetSpend_netsRefunds_andNeverGoesNegative() throws {
        let currency = [checking: AppPreferences.displayCurrencyCode]
        let dinner = try add("-423.90", dining)
        let payback = try add("352.66", dining)
        XCTAssertEqual(
            BudgetSummaryCalculator.convertedSpend(transactions: [dinner, payback], currencyByAccount: currency),
            d("71.24"))

        let refundOnly = try add("40", dining)
        XCTAssertEqual(
            BudgetSummaryCalculator.convertedSpend(transactions: [refundOnly], currencyByAccount: currency),
            0)
    }
}

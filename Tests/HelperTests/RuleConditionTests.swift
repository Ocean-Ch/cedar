import XCTest
@testable import Cedar

/// The persisted JSON contract for rule conditions and the matching semantics
/// of the extended vocabulary. Conditions are stored as JSON in the `rule`
/// table, so decoding must stay backward compatible forever.
final class RuleConditionTests: XCTestCase {

    private func roundTrip(_ condition: RuleCondition) throws -> RuleCondition {
        let data = try JSONEncoder().encode(condition)
        return try JSONDecoder().decode(RuleCondition.self, from: data)
    }

    // MARK: - Codable round-trips

    func test_allCases_roundTrip() throws {
        let accountId = UUID()
        let cases: [RuleCondition] = [
            .merchantContains("costco"),
            .noteContains("memo"),
            .amountGreaterThan(Decimal(string: "100.50")!),
            .amountLessThan(Decimal(string: "-20")!),
            .accountIs(accountId),
            .isExpense,
            .isIncome,
            .allOf([.merchantContains("amazon"), .isExpense, .accountIs(accountId)]),
        ]
        for condition in cases {
            XCTAssertEqual(try roundTrip(condition), condition)
        }
    }

    func test_legacyStoredJSON_stillDecodes() throws {
        // The exact shapes the original encoder wrote — rows like these exist
        // in user databases.
        let legacy = [
            #"{"type":"merchantContains","value":"starbucks"}"#,
            #"{"type":"amountGreaterThan","value":"250"}"#,
            #"{"type":"amountLessThan","value":"-10.5"}"#,
        ]
        let decoded = try legacy.map {
            try JSONDecoder().decode(RuleCondition.self, from: Data($0.utf8))
        }
        XCTAssertEqual(decoded[0], .merchantContains("starbucks"))
        XCTAssertEqual(decoded[1], .amountGreaterThan(250))
        XCTAssertEqual(decoded[2], .amountLessThan(Decimal(string: "-10.5")!))
    }

    func test_unknownType_throws() {
        let json = Data(#"{"type":"regexMatches","value":".*"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(RuleCondition.self, from: json))
    }

    // MARK: - Matching semantics

    private func txn(merchant: String = "Merchant", note: String? = nil,
                     amount: Decimal = -10, accountId: UUID = UUID()) -> Transaction {
        Transaction(id: UUID(), createdAt: Date(), accountId: accountId, amount: amount,
                    date: Date(), merchant: merchant, note: note)
    }

    func test_noteContains_caseInsensitive_nilNoteNeverMatches() {
        XCTAssertTrue(RuleEngine.matches(.noteContains("rent"), transaction: txn(note: "June RENT payment")))
        XCTAssertFalse(RuleEngine.matches(.noteContains("rent"), transaction: txn(note: nil)))
    }

    func test_accountIs() {
        let accountId = UUID()
        XCTAssertTrue(RuleEngine.matches(.accountIs(accountId), transaction: txn(accountId: accountId)))
        XCTAssertFalse(RuleEngine.matches(.accountIs(accountId), transaction: txn()))
    }

    func test_expenseIncome_bySign() {
        XCTAssertTrue(RuleEngine.matches(.isExpense, transaction: txn(amount: -5)))
        XCTAssertFalse(RuleEngine.matches(.isExpense, transaction: txn(amount: 5)))
        XCTAssertTrue(RuleEngine.matches(.isIncome, transaction: txn(amount: 5)))
        XCTAssertFalse(RuleEngine.matches(.isIncome, transaction: txn(amount: -5)))
    }

    func test_allOf_requiresEveryCondition() {
        let condition = RuleCondition.allOf([.merchantContains("costco"), .amountLessThan(-300)])
        XCTAssertTrue(RuleEngine.matches(condition, transaction: txn(merchant: "Costco", amount: -400)))
        XCTAssertFalse(RuleEngine.matches(condition, transaction: txn(merchant: "Costco", amount: -100)))
        XCTAssertFalse(RuleEngine.matches(condition, transaction: txn(merchant: "Loblaws", amount: -400)))
    }

    func test_emptyAllOf_neverMatches() {
        // A vacuous AND would match everything — dangerous default; reject it.
        XCTAssertFalse(RuleEngine.matches(.allOf([]), transaction: txn()))
    }
}

import XCTest
@testable import Cedar

/// Locks the conservative rules of `DuplicateImportDetector` — it must catch
/// cross-sync re-imports without ever touching legitimately-distinct rows or
/// user-edited transactions.
final class DuplicateImportDetectorTests: XCTestCase {

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func day(_ d: Int, hour: Int = 9) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 6; c.day = d; c.hour = hour
        return utc.date(from: c)!
    }

    private func txn(amount: String, account: UUID, date: Date, created: Date,
                     source: String? = "plaid", needsReview: Bool = true,
                     categoryId: UUID? = nil) -> Transaction {
        Transaction(id: UUID(), createdAt: created, accountId: account,
                    amount: Decimal(string: amount)!, date: date, merchant: "m",
                    categoryId: categoryId, isPending: false,
                    importSource: source, needsReview: needsReview)
    }

    /// Same account + day + amount, imported on two different sync days →
    /// detected; the newest copy is kept, the older is removed.
    func test_crossSyncDuplicate_keepsNewest_removesOlder() {
        let acc = UUID()
        let older = txn(amount: "5398.69", account: acc, date: day(30), created: day(30, hour: 4))
        let newer = txn(amount: "5398.69", account: acc, date: day(30), created: day(31, hour: 16))

        let groups = DuplicateImportDetector.duplicates(in: [older, newer], calendar: utc)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.kept.id, newer.id)
        XCTAssertEqual(groups.first?.removals.map(\.id), [older.id])
    }

    /// Two equal-amount rows from the *same* sync are almost always two real
    /// charges — never removed.
    func test_sameSyncSameAmount_isLeftAlone() {
        let acc = UUID()
        let a = txn(amount: "3", account: acc, date: day(10), created: day(30, hour: 6))
        let b = txn(amount: "3", account: acc, date: day(10), created: day(30, hour: 6))
        XCTAssertTrue(DuplicateImportDetector.duplicates(in: [a, b], calendar: utc).isEmpty)
    }

    /// A user-categorized copy is never eligible for removal.
    func test_userEditedCopy_isNotRemoved() {
        let acc = UUID()
        let edited = txn(amount: "100", account: acc, date: day(30), created: day(30, hour: 4),
                         needsReview: false, categoryId: UUID())
        let fresh = txn(amount: "100", account: acc, date: day(30), created: day(31, hour: 4))
        XCTAssertTrue(DuplicateImportDetector.duplicates(in: [edited, fresh], calendar: utc).isEmpty)
    }

    /// Non-Plaid (manual / CSV) rows are out of scope.
    func test_nonPlaidRows_ignored() {
        let acc = UUID()
        let a = txn(amount: "50", account: acc, date: day(30), created: day(30, hour: 4), source: "manual")
        let b = txn(amount: "50", account: acc, date: day(30), created: day(31, hour: 4), source: "manual")
        XCTAssertTrue(DuplicateImportDetector.duplicates(in: [a, b], calendar: utc).isEmpty)
    }

    /// Different amounts (or different accounts) never group.
    func test_differentAmounts_notGrouped() {
        let acc = UUID()
        let a = txn(amount: "10", account: acc, date: day(30), created: day(30, hour: 4))
        let b = txn(amount: "20", account: acc, date: day(30), created: day(31, hour: 4))
        XCTAssertTrue(DuplicateImportDetector.duplicates(in: [a, b], calendar: utc).isEmpty)
    }
}

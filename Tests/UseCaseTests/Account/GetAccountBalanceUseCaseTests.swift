import XCTest
@testable import Cedar

/// Pending transactions stay visible in lists but must never move an account
/// balance — Cedar pins to the bank's posted balance, so a pending charge that
/// later posts can't shift the total (see `Sequence.posted`).
final class GetAccountBalanceUseCaseTests: XCTestCase {

    private var accounts: MockAccountRepository!
    private var transactions: MockTransactionRepository!
    private var snapshots: MockAccountValueSnapshotRepository!
    private var sut: GetAccountBalanceUseCase!

    override func setUp() {
        super.setUp()
        accounts = MockAccountRepository()
        transactions = MockTransactionRepository()
        snapshots = MockAccountValueSnapshotRepository()
        sut = GetAccountBalanceUseCase(accounts: accounts, transactions: transactions,
                                       valueSnapshots: snapshots)
    }

    override func tearDown() {
        accounts = nil; transactions = nil; snapshots = nil; sut = nil
        super.tearDown()
    }

    private func account(_ opening: String) -> Account {
        Account(id: UUID(), createdAt: Date(), name: "Checking",
                type: .chequing, currency: "USD",
                openingBalance: Decimal(string: opening)!)
    }

    private func txn(_ amount: String, account: UUID, pending: Bool = false) -> Transaction {
        Transaction(id: UUID(), createdAt: Date(), accountId: account,
                    amount: Decimal(string: amount)!, date: Date(), merchant: "t",
                    isPending: pending)
    }

    func test_execute_excludesPendingCharge() throws {
        let acc = account("100")
        try accounts.save(acc)
        try transactions.save(txn("-20", account: acc.id))                    // posted
        try transactions.save(txn("-749.29", account: acc.id, pending: true)) // pending

        let balance = try sut.execute(.init(id: acc.id))

        XCTAssertEqual(balance, Decimal(string: "80")!,
                       "posted only: 100 − 20; the −749.29 pending is ignored")
    }

    func test_executeAll_excludesPendingCharge() throws {
        let acc = account("500")
        try accounts.save(acc)
        try transactions.save(txn("200", account: acc.id))                    // posted
        try transactions.save(txn("-13.43", account: acc.id, pending: true))  // pending

        let balances = try sut.executeAll()

        XCTAssertEqual(balances[acc.id], Decimal(string: "700")!)
    }

    /// A pending charge doesn't touch the balance until the bank posts it —
    /// then it counts, exactly as the bank's own posted balance drops. That's
    /// what keeps Cedar tracking the bank without needing a re-reconcile.
    func test_pendingCountsOnlyOnceItPosts() throws {
        let acc = account("100")
        try accounts.save(acc)
        let pending = txn("-30", account: acc.id, pending: true)
        try transactions.save(pending)
        XCTAssertEqual(try sut.execute(.init(id: acc.id)), Decimal(string: "100")!,
                       "pending excluded: still 100")

        var posted = pending; posted.isPending = false
        try transactions.save(posted)
        XCTAssertEqual(try sut.execute(.init(id: acc.id)), Decimal(string: "70")!,
                       "once posted it counts: 100 − 30")
    }

    func test_postedTransactionsStillCount() throws {
        let acc = account("0")
        try accounts.save(acc)
        try transactions.save(txn("1000", account: acc.id))
        try transactions.save(txn("-250.50", account: acc.id))

        XCTAssertEqual(try sut.execute(.init(id: acc.id)), Decimal(string: "749.5")!)
    }

    // MARK: - Market-valued accounts

    private func snapshot(_ value: String, account: UUID, daysAgo: Int) -> AccountValueSnapshot {
        let day = Calendar.current.startOfDay(
            for: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!)
        return AccountValueSnapshot(accountId: account, date: day,
                                    value: Decimal(string: value)!, recordedAt: Date())
    }

    /// A brokerage's balance is what the market says today — the latest
    /// snapshot — not its opening balance plus a ledger that records no
    /// price moves.
    func test_execute_marketValuedAccount_usesLatestSnapshot() throws {
        let acc = account("2000")
        try accounts.save(acc)
        try transactions.save(txn("500", account: acc.id))   // a manual deposit
        try snapshots.save(snapshot("2480.10", account: acc.id, daysAgo: 3))
        try snapshots.save(snapshot("2611.42", account: acc.id, daysAgo: 0))

        XCTAssertEqual(try sut.execute(.init(id: acc.id)), Decimal(string: "2611.42")!,
                       "latest market value; the deposit is already inside it")
    }

    func test_executeAll_mixesLedgerAndMarketAccounts() throws {
        let bank = account("100")
        let brokerage = account("0")
        try accounts.save(bank)
        try accounts.save(brokerage)
        try transactions.save(txn("-40", account: bank.id))
        try snapshots.save(snapshot("5000", account: brokerage.id, daysAgo: 1))

        let balances = try sut.executeAll()

        XCTAssertEqual(balances[bank.id], Decimal(string: "60")!, "ledger account unaffected")
        XCTAssertEqual(balances[brokerage.id], Decimal(string: "5000")!)
    }
}

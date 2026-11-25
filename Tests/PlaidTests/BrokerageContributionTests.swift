import XCTest
@testable import Cedar

/// Coverage for transfers *into* a market-valued account (a brokerage linked
/// through Plaid Investments), whose arriving leg Cedar records itself — see
/// `BrokerageContribution`. Runs against a real in-memory DB so the use
/// cases, the sync's reconcile/removed paths, and the rule pass all execute
/// for real.
@MainActor
final class BrokerageContributionTests: XCTestCase {

    private var container: DependencyContainer!
    private var checking: UUID!
    private var brokerage: UUID!
    private var cadSavings: UUID!

    override func setUp() {
        super.setUp()
        container = DependencyContainer(db: try! AppDatabase.makeInMemory())
        checking = UUID(); brokerage = UUID(); cadSavings = UUID()
        for (id, name, type, currency) in [
            (checking!, "Chase Checking", AccountType.chequing, "USD"),
            (brokerage!, "Fidelity Brokerage", AccountType.investment, "USD"),
            (cadSavings!, "TD Savings", AccountType.savings, "CAD"),
        ] {
            try! container.accountRepo.save(
                Account(id: id, createdAt: Date(), name: name, type: type,
                        currency: currency, openingBalance: 0))
        }
        // What makes the brokerage market-valued.
        try! container.accountValueSnapshotRepo.save(AccountValueSnapshot(
            accountId: brokerage, date: Calendar.current.startOfDay(for: Date()),
            value: 10_000, recordedAt: Date()))
    }

    override func tearDown() {
        container = nil; checking = nil; brokerage = nil; cadSavings = nil
        super.tearDown()
    }

    // MARK: - Builders

    @discardableResult
    private func saveOutflow(
        _ amount: String = "-500.00",
        account: UUID? = nil,
        merchant: String = "FID BKG SVC LLC MONEYLINE",
        plaidId: String? = nil
    ) -> Transaction {
        let txn = Transaction(
            id: UUID(), createdAt: Date(), accountId: account ?? checking,
            amount: Decimal(string: amount)!, date: Date(), merchant: merchant,
            plaidTransactionId: plaidId ?? UUID().uuidString, importSource: "plaid",
            needsReview: true,
            plaidCategory: "TRANSFER_OUT_INVESTMENT_AND_RETIREMENT_FUNDS")
        try! container.transactionRepo.save(txn)
        return txn
    }

    private func fetch(_ id: UUID) -> Transaction? {
        try? container.transactionRepo.fetch(id: id)
    }

    private func legs(in account: UUID) -> [Transaction] {
        ((try? container.transactionRepo.fetchAll(filter: TransactionFilter(accountId: account))) ?? [])
            .filter(BrokerageContribution.isLeg)
    }

    private func addTransferRule(merchant: String = "FID BKG", to account: UUID? = nil) {
        _ = try! container.createRule.execute(.init(
            name: "Fidelity", condition: .merchantContains(merchant),
            action: .transferToAccount(account ?? brokerage), priority: nil))
    }

    // MARK: - Marking by hand

    func test_mark_pairsOutflowWithNewLegInBrokerage() throws {
        let out = saveOutflow()
        let leg = try container.markTransferToAccount.execute(
            .init(transactionId: out.id, toAccountId: brokerage))

        let paired = try XCTUnwrap(fetch(out.id))
        XCTAssertNotNil(paired.transferPairId)
        XCTAssertEqual(paired.transferPairId, leg.transferPairId)
        XCTAssertEqual(paired.transferSource, .manual)
        XCTAssertFalse(paired.needsReview, "a transfer leaves the review queue")
        XCTAssertEqual(leg.accountId, brokerage)
        XCTAssertEqual(leg.amount, 500)
        XCTAssertEqual(leg.merchant, "Transfer from Chase Checking")
        XCTAssertTrue(BrokerageContribution.isLeg(leg))
    }

    func test_mark_leavesBrokerageBalanceAtMarketValue() throws {
        let out = saveOutflow()
        try container.markTransferToAccount.execute(.init(transactionId: out.id, toAccountId: brokerage))
        XCTAssertEqual(try container.getAccountBalance.execute(.init(id: brokerage)), 10_000,
                       "the recorded deposit must not move a market-valued balance")
    }

    func test_mark_refusesLedgerDestination() {
        let out = saveOutflow()
        XCTAssertThrowsError(try container.markTransferToAccount.execute(
            .init(transactionId: out.id, toAccountId: cadSavings)),
            "a ledger account records its own deposits — a second leg would double-count")
        XCTAssertNil(fetch(out.id)?.transferPairId)
    }

    func test_mark_refusesInflowAndCrossCurrency() throws {
        let inflow = saveOutflow("250.00")
        XCTAssertThrowsError(try container.markTransferToAccount.execute(
            .init(transactionId: inflow.id, toAccountId: brokerage)))

        let cadOut = saveOutflow(account: cadSavings)
        XCTAssertThrowsError(try container.markTransferToAccount.execute(
            .init(transactionId: cadOut.id, toAccountId: brokerage)),
            "CAD out can't become USD in — Cedar can't invent the arriving amount")
    }

    func test_mark_keepsManualCategoryButClearsAutoOne() throws {
        let category = try XCTUnwrap(container.categoryRepo.fetchAll().first)
        var auto = saveOutflow()
        auto.categoryId = category.id; auto.categorySource = .plaid
        try container.transactionRepo.save(auto)
        var manual = saveOutflow()
        manual.categoryId = category.id; manual.categorySource = .manual
        try container.transactionRepo.save(manual)

        try container.markTransferToAccount.execute(.init(transactionId: auto.id, toAccountId: brokerage))
        try container.markTransferToAccount.execute(.init(transactionId: manual.id, toAccountId: brokerage))

        XCTAssertNil(fetch(auto.id)?.categoryId)
        XCTAssertEqual(fetch(manual.id)?.categoryId, category.id)
    }

    // MARK: - Undoing

    func test_unmark_deletesLegAndFreesOutflow() throws {
        let out = saveOutflow()
        let leg = try container.markTransferToAccount.execute(.init(transactionId: out.id, toAccountId: brokerage))

        try container.unmarkTransfer.execute(.init(id: out.id))

        XCTAssertNil(fetch(leg.id), "a contribution leg never outlives its transfer")
        XCTAssertNil(fetch(out.id)?.transferPairId)
        XCTAssertNil(fetch(out.id)?.transferSource)
    }

    func test_deletingLeg_keepsTheBankOutflow() throws {
        let out = saveOutflow()
        let leg = try container.markTransferToAccount.execute(.init(transactionId: out.id, toAccountId: brokerage))

        try container.deleteTransaction.execute(.init(id: leg.id))

        XCTAssertNil(fetch(leg.id))
        let survivor = try XCTUnwrap(fetch(out.id), "the bank's own row must survive")
        XCTAssertNil(survivor.transferPairId)
    }

    func test_deletingOutflow_takesLegWithIt() throws {
        let out = saveOutflow()
        let leg = try container.markTransferToAccount.execute(.init(transactionId: out.id, toAccountId: brokerage))

        try container.deleteTransaction.execute(.init(id: out.id))

        XCTAssertNil(fetch(out.id))
        XCTAssertNil(fetch(leg.id))
    }

    func test_deletingBrokerage_unpairsBankOutflows() throws {
        let out = saveOutflow()
        try container.markTransferToAccount.execute(.init(transactionId: out.id, toAccountId: brokerage))

        try container.deleteAccount.execute(.init(id: brokerage))

        let survivor = try XCTUnwrap(fetch(out.id), "deleting the brokerage must not delete Chase rows")
        XCTAssertNil(survivor.transferPairId)
    }

    // MARK: - Sync

    func test_reconcile_deletesOrphanedLeg() throws {
        let out = saveOutflow()
        let leg = try container.markTransferToAccount.execute(.init(transactionId: out.id, toAccountId: brokerage))
        try container.transactionRepo.delete(id: out.id)  // gone out-of-band

        container.plaidSyncEngine.reconcileTransferPairs()

        XCTAssertNil(fetch(leg.id), "an orphaned leg would read as a deposit from nowhere")
    }

    func test_reconcile_legFollowsRestatedOutflow() throws {
        var out = saveOutflow("-500.00")
        let leg = try container.markTransferToAccount.execute(.init(transactionId: out.id, toAccountId: brokerage))
        out = try XCTUnwrap(fetch(out.id))
        out.amount = Decimal(string: "-512.34")!
        out.date = out.date.addingTimeInterval(-86_400)
        try container.transactionRepo.save(out)

        container.plaidSyncEngine.reconcileTransferPairs()

        let refreshed = try XCTUnwrap(fetch(leg.id))
        XCTAssertEqual(refreshed.amount, Decimal(string: "512.34"))
        XCTAssertEqual(refreshed.date, out.date)
        XCTAssertEqual(fetch(out.id)?.transferPairId, refreshed.transferPairId,
                       "a contribution pair is never unlinked by reconcile")
    }

    func test_removedOutflow_deletesLeg() throws {
        let out = saveOutflow(plaidId: "gone")
        let leg = try container.markTransferToAccount.execute(.init(transactionId: out.id, toAccountId: brokerage))
        let page = SyncTransactionsResponse(
            added: [], modified: [],
            removed: [PlaidRemovedTransaction(transaction_id: "gone", account_id: nil)],
            next_cursor: "c", has_more: false)

        _ = try container.plaidSyncEngine.applyPage(page, rules: [])

        XCTAssertNil(fetch(out.id))
        XCTAssertNil(fetch(leg.id))
    }

    // MARK: - Rules

    func test_rule_linksMatchingOutflowsOnly() throws {
        let fidelity = saveOutflow()
        let groceries = saveOutflow("-80.00", merchant: "WHOLE FOODS")
        let refund = saveOutflow("40.00")  // matches the merchant but is money in
        addTransferRule()

        let output = try container.applyTransferRules.execute()

        XCTAssertEqual(output.linked, 1)
        XCTAssertNotNil(fetch(fidelity.id)?.transferPairId)
        XCTAssertNil(fetch(groceries.id)?.transferPairId)
        XCTAssertNil(fetch(refund.id)?.transferPairId)
        XCTAssertEqual(legs(in: brokerage).count, 1)
    }

    func test_rule_isIdempotent() throws {
        saveOutflow()
        addTransferRule()
        _ = try container.applyTransferRules.execute()
        let second = try container.applyTransferRules.execute()
        XCTAssertEqual(second.linked, 0)
        XCTAssertEqual(legs(in: brokerage).count, 1)
    }

    func test_rule_skipsOutflowAlreadyPaired() throws {
        let out = saveOutflow()
        var paired = out
        paired.transferPairId = UUID(); paired.transferSource = .auto
        try container.transactionRepo.save(paired)
        addTransferRule()

        XCTAssertEqual(try container.applyTransferRules.execute().linked, 0,
                       "a real two-sided pair always wins over a rule")
    }

    func test_rule_toLedgerAccountDoesNothing() throws {
        saveOutflow()
        addTransferRule(to: cadSavings)
        XCTAssertEqual(try container.applyTransferRules.execute().linked, 0)
    }

    func test_inactiveRuleDoesNothing() throws {
        saveOutflow()
        addTransferRule()
        var rule = try XCTUnwrap(container.ruleRepo.fetchAll().first)
        rule.isActive = false
        try container.ruleRepo.save(rule)
        XCTAssertEqual(try container.applyTransferRules.execute().linked, 0)
    }

    func test_ruleAction_roundTripsThroughJSON() throws {
        let action = RuleAction.transferToAccount(brokerage)
        let decoded = try JSONDecoder().decode(RuleAction.self, from: JSONEncoder().encode(action))
        XCTAssertEqual(decoded, action)
    }

    func test_ruleEngine_leavesTransactionAloneForTransferAction() {
        let out = saveOutflow()
        let rule = Rule(id: UUID(), createdAt: Date(), name: "r",
                        condition: .merchantContains("FID"), action: .transferToAccount(brokerage),
                        priority: 0, isActive: true)
        let (result, tags) = RuleEngine.apply([rule], to: out, validCategoryIds: [])
        XCTAssertEqual(result, out)
        XCTAssertTrue(tags.isEmpty)
    }

    // MARK: - Account stats

    /// A brokerage's chart follows its market value. Rewinding the ledger
    /// instead would draw a recorded deposit as a price move.
    func test_periodStats_marketValuedAccountIgnoresDeposits() throws {
        let now = Date()
        let start = now.addingTimeInterval(-10 * 86_400)
        let day = { (offset: Int) in Calendar.current.startOfDay(for: now.addingTimeInterval(Double(offset) * 86_400)) }
        let snapshots = [
            AccountValueSnapshot(accountId: brokerage, date: day(-12), value: 9_000, recordedAt: now),
            AccountValueSnapshot(accountId: brokerage, date: day(0), value: 9_900, recordedAt: now),
        ]
        let deposit = Transaction(id: UUID(), createdAt: now, accountId: brokerage, amount: 5_000,
                                  date: day(-3), merchant: "Transfer from Chase",
                                  transferPairId: UUID(), importSource: BrokerageContribution.importSource)

        let stats = AccountPeriodStatsCalculator.make(
            liveBalance: 9_900, transactions: [deposit], windowStart: start,
            referenceDate: now, valueSnapshots: snapshots)

        XCTAssertEqual(try XCTUnwrap(stats.percentChange), 10, accuracy: 0.001,
                       "9,000 → 9,900 is +10%, whatever was deposited")
        XCTAssertEqual(stats.sparkline.first, 9_000)
        XCTAssertEqual(stats.sparkline.last, 9_900)
        XCTAssertEqual(stats.transfersIn, 5_000, "the deposit still shows as money moved in")
    }

    // MARK: - Holdings

    func test_holdings_sortedWithTotals() throws {
        func holding(_ ticker: String, value: Decimal, cost: Decimal?) -> InvestmentHolding {
            InvestmentHolding(id: UUID(), accountId: brokerage, securityId: ticker, ticker: ticker,
                              name: ticker, securityType: "etf", quantity: 1, price: value,
                              value: value, costBasis: cost, currency: "USD", asOf: Date())
        }
        try container.investmentHoldingRepo.replace(accountId: brokerage, with: [
            holding("BND", value: 2_500, cost: 2_600),
            holding("VTI", value: 7_500, cost: 6_000),
        ])

        let output = try container.getAccountHoldings.execute(accountId: brokerage)

        XCTAssertEqual(output.holdings.map(\.ticker), ["VTI", "BND"], "largest position first")
        XCTAssertEqual(output.totalValue, 10_000)
        XCTAssertEqual(output.totalCostBasis, 8_600)
        XCTAssertEqual(output.totalGain, 1_400)
        XCTAssertEqual(output.weight(of: output.holdings[0]), Decimal(string: "0.75"))
    }

    func test_holdings_noTotalCostWhenAnyPositionLacksIt() throws {
        try container.investmentHoldingRepo.replace(accountId: brokerage, with: [
            InvestmentHolding(id: UUID(), accountId: brokerage, securityId: "a", ticker: "A", name: "A",
                              securityType: "equity", quantity: 1, price: 10, value: 10, costBasis: 8,
                              currency: "USD", asOf: Date()),
            InvestmentHolding(id: UUID(), accountId: brokerage, securityId: "cash", ticker: nil,
                              name: "Cash", securityType: "cash", quantity: 5, price: 1, value: 5,
                              costBasis: nil, currency: "USD", asOf: Date()),
        ])
        let output = try container.getAccountHoldings.execute(accountId: brokerage)
        XCTAssertNil(output.totalCostBasis, "a partial sum would overstate the gain")
        XCTAssertNil(output.totalGain)
    }
}

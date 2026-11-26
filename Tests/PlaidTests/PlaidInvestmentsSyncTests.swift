import XCTest
@testable import Cedar

/// Coverage for brokerage sync (Plaid Investments): holdings land in the DB,
/// today's market value becomes the account's live balance, and the product
/// gate keeps Cedar from calling an endpoint that would add a second paid
/// product to an Item. Runs `applyHoldings` against a real in-memory DB with
/// hand-built responses, like the other Plaid tests.
@MainActor
final class PlaidInvestmentsSyncTests: XCTestCase {

    private var container: DependencyContainer!
    private var engine: PlaidSyncEngine!
    private var brokerageId: UUID!
    private let connectionId = UUID()
    private let plaidBrokerageId = "plaid-brokerage-1"

    override func setUp() {
        super.setUp()
        let db = try! AppDatabase.makeInMemory()
        container = DependencyContainer(db: db)
        engine = container.plaidSyncEngine
        brokerageId = UUID()
        try! container.accountRepo.save(
            Account(id: brokerageId, createdAt: Date(), name: "Fidelity Individual",
                    type: .investment, currency: "USD", openingBalance: 1000))
        try! container.plaidAccountLinkRepo.save(
            PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: plaidBrokerageId,
                             plaidConnectionId: connectionId, cedarAccountId: brokerageId,
                             plaidAccountName: "Individual", plaidAccountType: "investment",
                             plaidAccountSubtype: "brokerage"))
    }

    override func tearDown() {
        container = nil; engine = nil; brokerageId = nil
        super.tearDown()
    }

    // MARK: - Builders

    private func plaidAccount(id: String, type: String = "investment", balance: Double?) -> PlaidAccount {
        PlaidAccount(account_id: id, name: "Individual", mask: "1234", type: type,
                     subtype: type == "investment" ? "brokerage" : "checking",
                     balances: PlaidBalances(current: balance, available: nil, iso_currency_code: "USD"))
    }

    private func response(balance: Double?, holdings: [PlaidHolding]) -> InvestmentHoldingsResponse {
        InvestmentHoldingsResponse(
            accounts: [plaidAccount(id: plaidBrokerageId, balance: balance)],
            holdings: holdings,
            securities: [
                PlaidSecurity(security_id: "sec-vti", name: "Vanguard Total Stock Market ETF",
                              ticker_symbol: "VTI", type: "etf", iso_currency_code: "USD"),
                PlaidSecurity(security_id: "sec-fxaix", name: "Fidelity 500 Index Fund",
                              ticker_symbol: "FXAIX", type: "mutual fund", iso_currency_code: "USD"),
            ])
    }

    private func holding(_ securityId: String, quantity: Double, price: Double,
                         value: Double, costBasis: Double? = nil) -> PlaidHolding {
        PlaidHolding(account_id: plaidBrokerageId, security_id: securityId, quantity: quantity,
                     institution_price: price, institution_value: value, cost_basis: costBasis,
                     iso_currency_code: "USD", institution_price_as_of: "2026-11-07")
    }

    // MARK: - Holdings + value

    func test_applyHoldings_storesPositionsAndMarketValueBecomesBalance() throws {
        engine.applyHoldings(
            response(balance: 2611.42, holdings: [
                holding("sec-vti", quantity: 5.5, price: 301.17, value: 1656.44, costBasis: 1500),
                holding("sec-fxaix", quantity: 4.123456, price: 231.5, value: 954.58),
            ]),
            connectionId: connectionId)

        let positions = try container.investmentHoldingRepo.fetch(accountId: brokerageId)
        XCTAssertEqual(positions.count, 2)
        let vti = try XCTUnwrap(positions.first { $0.ticker == "VTI" })
        XCTAssertEqual(vti.quantity, Decimal(string: "5.5")!)
        XCTAssertEqual(vti.value, Decimal(string: "1656.44")!)
        XCTAssertEqual(vti.costBasis, Decimal(string: "1500")!)
        let fxaix = try XCTUnwrap(positions.first { $0.ticker == "FXAIX" })
        XCTAssertEqual(fxaix.quantity, Decimal(string: "4.123456")!, "fractional shares keep full precision")
        XCTAssertNil(fxaix.costBasis)

        XCTAssertEqual(try container.getAccountBalance.execute(.init(id: brokerageId)),
                       Decimal(string: "2611.42")!,
                       "the brokerage's balance (positions + cash), not the 1,000 opening balance")
        XCTAssertEqual(try container.getNetWorth.execute().netWorth, Decimal(string: "2611.42")!)
    }

    func test_applyHoldings_secondSyncSameDay_overwritesValueAndPositions() throws {
        engine.applyHoldings(
            response(balance: 2000, holdings: [holding("sec-vti", quantity: 5, price: 300, value: 1500),
                                               holding("sec-fxaix", quantity: 2, price: 250, value: 500)]),
            connectionId: connectionId)
        engine.applyHoldings(
            response(balance: 2050, holdings: [holding("sec-vti", quantity: 5, price: 310, value: 1550)]),
            connectionId: connectionId)

        let snapshots = try container.accountValueSnapshotRepo.fetchAll()
        XCTAssertEqual(snapshots.count, 1, "one value per account per day")
        XCTAssertEqual(snapshots.first?.value, Decimal(2050))
        XCTAssertEqual(try container.investmentHoldingRepo.fetch(accountId: brokerageId).map(\.ticker), ["VTI"],
                       "a position the brokerage stopped reporting (sold) disappears")
    }

    func test_applyHoldings_noBalance_fallsBackToSumOfPositions() throws {
        engine.applyHoldings(
            response(balance: nil, holdings: [holding("sec-vti", quantity: 1, price: 300, value: 300),
                                              holding("sec-fxaix", quantity: 1, price: 200, value: 200)]),
            connectionId: connectionId)

        XCTAssertEqual(try container.accountValueSnapshotRepo.fetchAll().first?.value, Decimal(500))
    }

    func test_applyHoldings_ignoresUnmappedAccounts() throws {
        let unmapped = InvestmentHoldingsResponse(
            accounts: [plaidAccount(id: "plaid-ira-unmapped", balance: 9999)],
            holdings: [],
            securities: [])
        engine.applyHoldings(unmapped, connectionId: connectionId)

        XCTAssertTrue(try container.accountValueSnapshotRepo.fetchAll().isEmpty)
        XCTAssertEqual(try container.getAccountBalance.execute(.init(id: brokerageId)), Decimal(1000),
                       "still a ledger account until its own value arrives")
    }

    // MARK: - Non-investment accounts on a brokerage link

    /// A brokerage link gets no ledger, so its cash and credit accounts must
    /// follow Plaid's reported balance — signed, debts negative — instead of
    /// freezing at their opening balance. Investment accounts are left to
    /// `applyHoldings`.
    func test_recordReportedValues_cashAndCardFollowPlaidBalance() throws {
        let cashId = UUID(), cardId = UUID()
        try container.accountRepo.save(
            Account(id: cashId, createdAt: Date(), name: "Cash Management",
                    type: .cash, currency: "USD", openingBalance: 100))
        try container.accountRepo.save(
            Account(id: cardId, createdAt: Date(), name: "Fidelity Visa",
                    type: .credit, currency: "USD", openingBalance: -50))
        for (plaidId, cedarId, type) in [("plaid-cash", cashId, "depository"), ("plaid-card", cardId, "credit")] {
            try container.plaidAccountLinkRepo.save(
                PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: plaidId,
                                 plaidConnectionId: connectionId, cedarAccountId: cedarId,
                                 plaidAccountName: plaidId, plaidAccountType: type,
                                 plaidAccountSubtype: type))
        }

        engine.recordReportedValues(
            [plaidAccount(id: "plaid-cash", type: "depository", balance: 812.5),
             plaidAccount(id: "plaid-card", type: "credit", balance: 120),
             plaidAccount(id: plaidBrokerageId, balance: 9999)],
            connectionId: connectionId, products: [.investments])

        let balances = try container.getAccountBalance.executeAll()
        XCTAssertEqual(balances[cashId], Decimal(string: "812.5")!)
        XCTAssertEqual(balances[cardId], Decimal(-120), "a card balance is a debt")
        XCTAssertEqual(balances[brokerageId], Decimal(1000),
                       "investment accounts are valued by holdings, not here")
    }

    // MARK: - A brokerage shared through a bank link

    /// Chase's Self-Directed added to the Chase Transactions Item: no
    /// holdings and no ledger rows ever arrive for it, so it follows the
    /// balance Chase reports — becoming market-valued — while the bank's own
    /// checking account stays on its ledger.
    func test_recordReportedValues_brokerageOnBankItem_followsReportedValue() throws {
        let checkingId = UUID()
        try container.accountRepo.save(
            Account(id: checkingId, createdAt: Date(), name: "Chase Checking",
                    type: .chequing, currency: "USD", openingBalance: 25))
        try container.plaidAccountLinkRepo.save(
            PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: "plaid-checking",
                             plaidConnectionId: connectionId, cedarAccountId: checkingId,
                             plaidAccountName: "TOTAL CHECKING", plaidAccountType: "depository",
                             plaidAccountSubtype: "checking"))

        engine.recordReportedValues(
            [plaidAccount(id: plaidBrokerageId, balance: 3012.4),
             plaidAccount(id: "plaid-checking", type: "depository", balance: 4812.66)],
            connectionId: connectionId, products: [.transactions])

        let balances = try container.getAccountBalance.executeAll()
        XCTAssertEqual(balances[brokerageId], Decimal(string: "3012.4")!)
        XCTAssertEqual(balances[checkingId], Decimal(25), "a bank account stays on its ledger")
        XCTAssertEqual(try container.accountValueSnapshotRepo.fetchAll().map(\.accountId), [brokerageId])
    }

    /// An Item with both products leaves every account to its own product.
    func test_recordReportedValues_itemWithBothProducts_recordsNothing() throws {
        engine.recordReportedValues(
            [plaidAccount(id: plaidBrokerageId, balance: 3012.4)],
            connectionId: connectionId, products: [.transactions, .investments])
        XCTAssertTrue(try container.accountValueSnapshotRepo.fetchAll().isEmpty)
    }

    // MARK: - Product gate

    /// Calling a product endpoint on an Item that lacks the product adds it
    /// and starts its subscription — so the engine only calls what's there.
    func test_products_investmentsOnlyItem_neverRunsTransactionsSync() {
        let item = PlaidItem(item_id: "i", institution_id: "ins_12",
                             products: ["investments"], billed_products: ["investments"])
        XCTAssertEqual(PlaidSyncEngine.products(of: item), [.investments])
    }

    func test_products_bankItem_runsTransactionsOnly() {
        let item = PlaidItem(item_id: "i", institution_id: "ins_56",
                             products: ["transactions"], billed_products: ["transactions"])
        XCTAssertEqual(PlaidSyncEngine.products(of: item), [.transactions])
    }

    func test_products_itemWithoutProductLists_treatedAsTransactions() {
        let item = PlaidItem(item_id: "i", institution_id: "ins_56")
        XCTAssertEqual(PlaidSyncEngine.products(of: item), [.transactions],
                       "every Item Cedar made before brokerage support is a transactions Item")
    }
}

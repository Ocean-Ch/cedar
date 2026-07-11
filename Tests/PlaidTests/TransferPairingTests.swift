import XCTest
@testable import Cedar

/// Unit coverage for `PlaidSyncEngine`'s transfer-pairing logic (plaid-gaps
/// #4). Plaid's sandbox only emits one-sided transfers, so the pairing path
/// can't be exercised end-to-end there — these tests prove the positive case
/// (a matched credit-card payment pairs) and the guards that keep it from
/// false-pairing unrelated transactions.
@MainActor
final class TransferPairingTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func txn(
        _ amount: String,
        account: UUID,
        dayOffset: Int = 0,
        category: String? = "TRANSFER_OUT_ACCOUNT_TRANSFER",
        merchant: String = "test"
    ) -> Transaction {
        Transaction(
            id: UUID(),
            createdAt: base,
            accountId: account,
            amount: Decimal(string: amount)!,
            date: Calendar.current.date(byAdding: .day, value: dayOffset, to: base)!,
            merchant: merchant,
            importSource: "plaid",
            plaidCategory: category
        )
    }

    // MARK: - Positive case

    func test_match_creditCardPayment_pairsBothLegs() {
        let checking = UUID(), card = UUID()
        // Money out of checking, matching credit onto the card a day later.
        let out = txn("-200.00", account: checking, dayOffset: 0, category: "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT")
        let credit = txn("200.00", account: card, dayOffset: 1, category: "TRANSFER_IN_ACCOUNT_TRANSFER")

        let pairs = PlaidSyncEngine.matchTransferPairs([out, credit], windowDays: 5)

        XCTAssertEqual(pairs.count, 1)
        let (a, b) = pairs[0]
        XCTAssertEqual(a.id, out.id, "first element should be the outflow")
        XCTAssertEqual(b.id, credit.id, "second element should be the inflow")
        XCTAssertTrue(a.amount < 0 && b.amount > 0)
    }

    func test_match_multipleTransfers_pairsEachByNearestDate() {
        let a = UUID(), b = UUID()
        let pairs = PlaidSyncEngine.matchTransferPairs([
            txn("-300.00", account: a, dayOffset: 0),
            txn("300.00", account: b, dayOffset: 1),
            txn("-300.00", account: a, dayOffset: 30),
            txn("300.00", account: b, dayOffset: 31),
        ], windowDays: 5)

        XCTAssertEqual(pairs.count, 2)
        // Each pair's legs post within the window of each other.
        for (out, inflow) in pairs {
            XCTAssertLessThanOrEqual(abs(out.date.timeIntervalSince(inflow.date)), TimeInterval(5 * 86400))
        }
    }

    // MARK: - Guards (no false positives)

    func test_match_differentMagnitudes_doesNotPair() {
        let a = UUID(), b = UUID()
        let pairs = PlaidSyncEngine.matchTransferPairs([
            txn("-200.00", account: a),
            txn("199.00", account: b),
        ], windowDays: 5)
        XCTAssertTrue(pairs.isEmpty)
    }

    func test_match_sameAccount_doesNotPair() {
        let a = UUID()
        let pairs = PlaidSyncEngine.matchTransferPairs([
            txn("-200.00", account: a, dayOffset: 0),
            txn("200.00", account: a, dayOffset: 0),
        ], windowDays: 5)
        XCTAssertTrue(pairs.isEmpty)
    }

    func test_match_outsideDateWindow_doesNotPair() {
        let a = UUID(), b = UUID()
        let pairs = PlaidSyncEngine.matchTransferPairs([
            txn("-200.00", account: a, dayOffset: 0),
            txn("200.00", account: b, dayOffset: 10),
        ], windowDays: 5)
        XCTAssertTrue(pairs.isEmpty)
    }

    func test_match_sameSign_doesNotPair() {
        let a = UUID(), b = UUID()
        let pairs = PlaidSyncEngine.matchTransferPairs([
            txn("-200.00", account: a),
            txn("-200.00", account: b),
        ], windowDays: 5)
        XCTAssertTrue(pairs.isEmpty)
    }

    /// Mirrors the Plaid sandbox data: one-sided outflows of various amounts
    /// plus one unrelated small inflow. Nothing should pair.
    func test_match_sandboxLikeOneSided_doesNotPair() {
        let cd = UUID(), saving = UUID(), money = UUID(), card = UUID()
        let pairs = PlaidSyncEngine.matchTransferPairs([
            txn("-1000.00", account: cd, dayOffset: 0),
            txn("-5850.00", account: money, dayOffset: 0),
            txn("-2078.50", account: card, dayOffset: 0),
            txn("-25.00", account: saving, dayOffset: 0),
            txn("4.22", account: saving, dayOffset: -4),
        ], windowDays: 5)
        XCTAssertTrue(pairs.isEmpty)
    }

    // MARK: - Currency guard

    /// The 2026-06 regression: a −500 USD Chase transfer paired against a
    /// +500 CAD TD inflow three days away. Equal magnitude across different
    /// currencies is never the same money.
    func test_match_differentCurrencies_doesNotPair() {
        let usd = UUID(), cad = UUID()
        let pairs = PlaidSyncEngine.matchTransferPairs([
            txn("-500.00", account: usd, dayOffset: 0),
            txn("500.00", account: cad, dayOffset: 1),
        ], windowDays: 5, currencyByAccount: [usd: "USD", cad: "CAD"])
        XCTAssertTrue(pairs.isEmpty)
    }

    func test_match_sameCurrency_prefersCurrencyMatchOverNearerForeignLeg() {
        let chaseChecking = UUID(), chaseSavings = UUID(), tdChequing = UUID()
        let out = txn("-500.00", account: chaseChecking, dayOffset: 3)
        let foreignNearer = txn("500.00", account: tdChequing, dayOffset: 0)
        let domestic = txn("500.00", account: chaseSavings, dayOffset: 3)
        let pairs = PlaidSyncEngine.matchTransferPairs(
            [out, foreignNearer, domestic], windowDays: 5,
            currencyByAccount: [chaseChecking: "USD", chaseSavings: "USD", tdChequing: "CAD"])
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs[0].1.id, domestic.id, "must pair within the same currency")
    }

    // MARK: - Reference-token tiebreak

    /// The 2026-06 regression a date tiebreak cannot fix: two same-day +5,000
    /// inflows, one carrying the outflow's bank code ("RZ034"), one from an
    /// external sender. The shared code wins.
    func test_match_sameDayTie_brokenBySharedReferenceToken() {
        let savings = UUID(), chequing = UUID()
        let out = txn("-5000.00", account: savings, merchant: "RZ034 TFR-TO 6523638")
        let external = txn("5000.00", account: chequing, merchant: "TFR-FR DONG K")
        let internalLeg = txn("5000.00", account: chequing, merchant: "RZ034 TFR-FR 6408796")
        let pairs = PlaidSyncEngine.matchTransferPairs([out, external, internalLeg], windowDays: 5)
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs[0].1.id, internalLeg.id, "the leg sharing the bank code must win the tie")
    }

    func test_match_sharedReferenceToken_beatsNearerDate() {
        let a = UUID(), b = UUID(), c = UUID()
        let out = txn("-300.00", account: a, dayOffset: 0, merchant: "HO423 TFR-TO 6523638")
        let nearerNoToken = txn("300.00", account: b, dayOffset: 0, merchant: "DEPOSIT")
        let fartherWithToken = txn("300.00", account: c, dayOffset: 2, merchant: "HO423 TFR-FR 6408796")
        let pairs = PlaidSyncEngine.matchTransferPairs([out, nearerNoToken, fartherWithToken], windowDays: 5)
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs[0].1.id, fartherWithToken.id, "a shared reference code outranks date proximity")
    }

    func test_referenceTokens_extractsBankCodesNotNoise() {
        // Mixed alphanumeric runs of 4+ qualify; digit-only runs need 5+.
        XCTAssertEqual(PlaidSyncEngine.referenceTokens(in: "LU100 TFR-TO 6523638"), ["LU100", "6523638"])
        XCTAssertTrue(PlaidSyncEngine.referenceTokens(
            in: "Online Transfer to SAV ...8723 transaction#: 29748827423 06/25")
            .contains("29748827423"))
        // Years / last-4 fragments / short codes must not create affinity.
        XCTAssertFalse(PlaidSyncEngine.referenceTokens(in: "FasTrak 2026").contains("2026"))
        XCTAssertFalse(PlaidSyncEngine.referenceTokens(in: "to SAV ...8723").contains("8723"))
        XCTAssertTrue(PlaidSyncEngine.referenceTokens(in: "PAYMENT - THANK YOU").isEmpty)
    }

    // MARK: - Category gate

    func test_isTransferCategory_recognizesTransferAndLoanPayments() {
        XCTAssertTrue(PlaidSyncEngine.isTransferCategory("TRANSFER_IN_OTHER_TRANSFER_IN"))
        XCTAssertTrue(PlaidSyncEngine.isTransferCategory("TRANSFER_OUT_ACCOUNT_TRANSFER"))
        XCTAssertTrue(PlaidSyncEngine.isTransferCategory("LOAN_PAYMENTS_CREDIT_CARD_PAYMENT"))
        XCTAssertTrue(PlaidSyncEngine.isTransferCategory("LOAN_PAYMENTS"))
    }

    func test_isTransferCategory_rejectsSpendingAndNil() {
        XCTAssertFalse(PlaidSyncEngine.isTransferCategory("FOOD_AND_DRINK_FAST_FOOD"))
        XCTAssertFalse(PlaidSyncEngine.isTransferCategory("TRANSPORTATION_TAXIS_AND_RIDE_SHARES"))
        XCTAssertFalse(PlaidSyncEngine.isTransferCategory(nil))
        XCTAssertFalse(PlaidSyncEngine.isTransferCategory(""))
    }

    // MARK: - Auto-pair gate (external destinations excluded)

    func test_isAutoPairable_allowsInternalMoves() {
        XCTAssertTrue(PlaidSyncEngine.isAutoPairable("TRANSFER_OUT_ACCOUNT_TRANSFER"))
        XCTAssertTrue(PlaidSyncEngine.isAutoPairable("TRANSFER_IN_ACCOUNT_TRANSFER"))
        XCTAssertTrue(PlaidSyncEngine.isAutoPairable("TRANSFER_OUT_SAVINGS"))
        XCTAssertTrue(PlaidSyncEngine.isAutoPairable("LOAN_PAYMENTS_CREDIT_CARD_PAYMENT"))
        // Credit-card payments land on the card as this generic inflow.
        XCTAssertTrue(PlaidSyncEngine.isAutoPairable("TRANSFER_IN_OTHER_TRANSFER_IN"))
    }

    /// P2P apps (Zelle/Venmo) and wires almost always leave the user's own
    /// accounts, so they are excluded from *automatic* pairing even though they
    /// still pass the broad `isTransferCategory` gate.
    func test_isAutoPairable_excludesAppsAndWires() {
        XCTAssertTrue(PlaidSyncEngine.isTransferCategory("TRANSFER_OUT_TRANSFER_OUT_FROM_APPS"))
        XCTAssertFalse(PlaidSyncEngine.isAutoPairable("TRANSFER_OUT_TRANSFER_OUT_FROM_APPS"))
        XCTAssertFalse(PlaidSyncEngine.isAutoPairable("TRANSFER_IN_TRANSFER_IN_FROM_APPS"))
        XCTAssertFalse(PlaidSyncEngine.isAutoPairable("TRANSFER_OUT_WIRE"))
        XCTAssertFalse(PlaidSyncEngine.isAutoPairable("TRANSFER_IN_WIRE"))
        XCTAssertFalse(PlaidSyncEngine.isAutoPairable(nil))
    }

    /// The named regression: a Zelle send that coincidentally equals an inflow in
    /// another account must not auto-pair.
    func test_match_zelleSend_isNotAutoPaired() {
        let checking = UUID(), savings = UUID()
        let zelle = txn("-2000.00", account: checking, dayOffset: 0,
                        category: "TRANSFER_OUT_TRANSFER_OUT_FROM_APPS")
        let coincidentalInflow = txn("2000.00", account: savings, dayOffset: 1,
                                     category: "TRANSFER_IN_ACCOUNT_TRANSFER")
        // The pure matcher pairs on amount/date alone; the category gate lives in
        // `pairTransfers`, so filter the candidates the way it does.
        let candidates = [zelle, coincidentalInflow].filter { PlaidSyncEngine.isAutoPairable($0.plaidCategory) }
        let pairs = PlaidSyncEngine.matchTransferPairs(candidates, windowDays: 5)
        XCTAssertTrue(pairs.isEmpty, "a Zelle send must not auto-pair against a coincidental inflow")
    }
}

import XCTest
@testable import Cedar

/// A bank reversal — a card payment that bounced — pairs with the entry it
/// undoes on sync, so neither counts as spending or income; and the sync's
/// transfer-reconcile pass leaves that pair alone.
@MainActor
final class ReversalPairingTests: XCTestCase {

    private let card = UUID()
    private let checking = UUID()

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func txn(
        _ amount: String, account: UUID? = nil, daysAgo: Double = 0,
        merchant: String = "Row", category: String? = nil,
        pending: Bool = false, source: String? = "plaid", pairId: UUID? = nil,
        transferSource: TransferSource? = nil
    ) -> Transaction {
        Transaction(
            id: UUID(), createdAt: Date(), accountId: account ?? card, amount: d(amount),
            date: Date().addingTimeInterval(-daysAgo * 86_400), merchant: merchant,
            transferPairId: pairId, isPending: pending, importSource: source,
            plaidCategory: category, transferSource: transferSource)
    }

    // MARK: - Matcher

    func test_bouncedPayment_pairsWithTheReturn() {
        let payment = txn("1700", merchant: "MOBILE PAYMENT - THANK YOU",
                          category: "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT")
        let returned = txn("-1700", merchant: "RETURNED CHECK/DECLIANK TRANSACTIONS",
                           category: "BANK_FEES_INSUFFICIENT_FUNDS")
        let pairs = PlaidSyncEngine.matchReversals([payment, returned], windowDays: 5)
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs.first?.0.id, returned.id)
        XCTAssertEqual(pairs.first?.1.id, payment.id)
    }

    func test_reversalWordInDescription_isEnough() {
        let payment = txn("250", merchant: "PAYMENT THANK YOU")
        let reversal = txn("-250", merchant: "PAYMENT REVERSAL")
        XCTAssertEqual(PlaidSyncEngine.matchReversals([payment, reversal], windowDays: 5).count, 1)
    }

    func test_equalAndOpposite_withoutReversalMarker_staysApart() {
        // A purchase and an unrelated refund of the same amount.
        let purchase = txn("-49.99", merchant: "Amazon", category: "GENERAL_MERCHANDISE_ONLINE_MARKETPLACES")
        let refund = txn("49.99", merchant: "Amazon", category: "GENERAL_MERCHANDISE_ONLINE_MARKETPLACES")
        XCTAssertTrue(PlaidSyncEngine.matchReversals([purchase, refund], windowDays: 5).isEmpty)
    }

    func test_otherAccount_differentAmount_outsideWindow_pending_neverPair() {
        let returned = txn("-1700", merchant: "RETURNED PAYMENT")
        let candidates = [
            txn("1700", account: checking),            // different account
            txn("1699.99"),                            // not exact
            txn("1700", daysAgo: 9),                   // outside the window
            txn("1700", pending: true),                // not posted yet
            txn("1700", source: nil),                  // hand-entered
        ]
        XCTAssertTrue(PlaidSyncEngine.matchReversals([returned] + candidates, windowDays: 5).isEmpty)
    }

    func test_alreadyPairedRows_areSkipped() {
        let payment = txn("1700", pairId: UUID())
        let returned = txn("-1700", merchant: "RETURNED PAYMENT")
        XCTAssertTrue(PlaidSyncEngine.matchReversals([payment, returned], windowDays: 5).isEmpty)
    }

    func test_nearestDatedOriginal_wins() {
        let older = txn("300", daysAgo: 4)
        let nearer = txn("300", daysAgo: 1)
        let returned = txn("-300", merchant: "RETURNED PAYMENT")
        let pairs = PlaidSyncEngine.matchReversals([older, nearer, returned], windowDays: 5)
        XCTAssertEqual(pairs.first?.1.id, nearer.id)
    }

    // MARK: - Reconcile pass keeps it

    func test_transferReconcile_keepsAutoReversalPair() throws {
        let container = DependencyContainer(db: try AppDatabase.makeInMemory())
        try container.accountRepo.save(
            Account(id: card, createdAt: Date(), name: "Card", type: .credit, currency: "USD", openingBalance: 0))
        let pairId = UUID()
        let payment = txn("1700", category: "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT",
                          pairId: pairId, transferSource: .auto)
        let returned = txn("-1700", category: "BANK_FEES_INSUFFICIENT_FUNDS",
                           pairId: pairId, transferSource: .auto)
        try container.transactionRepo.saveAll([payment, returned])

        container.plaidSyncEngine.reconcileTransferPairs()

        XCTAssertEqual(try container.transactionRepo.fetch(id: payment.id)?.transferPairId, pairId)
        XCTAssertEqual(try container.transactionRepo.fetch(id: returned.id)?.transferPairId, pairId)
    }
}

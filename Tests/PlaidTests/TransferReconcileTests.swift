import XCTest
@testable import Cedar

/// Coverage for `PlaidSyncEngine`'s transfer *reconciliation* — the pass that
/// undoes stale classifications (orphaned legs, or pairs the auto-gate no longer
/// allows) — and for the `removed`-path fix that un-pairs a survivor rather than
/// stranding it. Runs against a real in-memory DB so the fetch / save / delete
/// paths execute for real (issue #12).
@MainActor
final class TransferReconcileTests: XCTestCase {

    private var container: DependencyContainer!
    private var engine: PlaidSyncEngine!
    private var accountA: UUID!   // e.g. checking
    private var accountB: UUID!   // e.g. savings
    private let plaidAccountA = "acct-a"

    override func setUp() {
        super.setUp()
        let db = try! AppDatabase.makeInMemory()
        container = DependencyContainer(db: db)
        engine = container.plaidSyncEngine
        accountA = UUID()
        accountB = UUID()
        for (id, name) in [(accountA!, "Checking"), (accountB!, "Savings")] {
            try! container.accountRepo.save(
                Account(id: id, createdAt: Date(), name: name,
                        type: .chequing, currency: "USD", openingBalance: 0))
        }
        try! container.plaidAccountLinkRepo.save(
            PlaidAccountLink(id: UUID(), createdAt: Date(), plaidAccountId: plaidAccountA,
                             plaidConnectionId: UUID(), cedarAccountId: accountA,
                             plaidAccountName: "Checking", plaidAccountType: "depository",
                             plaidAccountSubtype: "checking"))
    }

    override func tearDown() {
        container = nil; engine = nil; accountA = nil; accountB = nil
        super.tearDown()
    }

    // MARK: - Builders

    @discardableResult
    private func saveTxn(
        amount: String,
        account: UUID,
        pairId: UUID?,
        category: String? = "TRANSFER_OUT_ACCOUNT_TRANSFER",
        source: String = "plaid",
        plaidId: String? = nil,
        transferSource: TransferSource? = nil
    ) -> Transaction {
        let txn = Transaction(
            id: UUID(), createdAt: Date(), accountId: account,
            amount: Decimal(string: amount)!, date: Date(), merchant: "test",
            transferPairId: pairId, plaidTransactionId: plaidId,
            importSource: source, plaidCategory: category,
            transferSource: transferSource)
        try! container.transactionRepo.save(txn)
        return txn
    }

    private func fetch(_ id: UUID) -> Transaction? {
        try? container.transactionRepo.fetch(id: id)
    }

    private func page(removed: [String]) -> SyncTransactionsResponse {
        SyncTransactionsResponse(
            added: [], modified: [],
            removed: removed.map { PlaidRemovedTransaction(transaction_id: $0, account_id: nil) },
            next_cursor: "c", has_more: false)
    }

    // MARK: - Reconcile: orphans

    func test_reconcile_unlinksOrphanedLeg() {
        let orphan = saveTxn(amount: "-2000.00", account: accountA, pairId: UUID(),
                             category: "TRANSFER_OUT_TRANSFER_OUT_FROM_APPS")
        engine.reconcileTransferPairs()
        XCTAssertNil(fetch(orphan.id)?.transferPairId, "a lone transfer leg must be un-paired")
    }

    // MARK: - Reconcile: tightened rules

    func test_reconcile_unlinksExcludedCategoryPair() {
        let pairId = UUID()
        // A $3,000 wire the old, broader auto-gate matched to a $3,000 inflow.
        let wire = saveTxn(amount: "-3000.00", account: accountA, pairId: pairId,
                           category: "TRANSFER_OUT_WIRE", transferSource: .auto)
        let inflow = saveTxn(amount: "3000.00", account: accountB, pairId: pairId,
                             category: "TRANSFER_IN_OTHER_TRANSFER_IN", transferSource: .auto)
        engine.reconcileTransferPairs()
        XCTAssertNil(fetch(wire.id)?.transferPairId)
        XCTAssertNil(fetch(inflow.id)?.transferPairId)
        XCTAssertNil(fetch(wire.id)?.transferSource, "unlinking must clear provenance too")
    }

    func test_reconcile_keepsHealthyInternalPair() {
        let pairId = UUID()
        let out = saveTxn(amount: "-500.00", account: accountA, pairId: pairId,
                          category: "TRANSFER_OUT_SAVINGS", transferSource: .auto)
        let inflow = saveTxn(amount: "500.00", account: accountB, pairId: pairId,
                             category: "TRANSFER_IN_ACCOUNT_TRANSFER", transferSource: .auto)
        engine.reconcileTransferPairs()
        XCTAssertEqual(fetch(out.id)?.transferPairId, pairId, "a valid internal transfer must stay paired")
        XCTAssertEqual(fetch(inflow.id)?.transferPairId, pairId)
    }

    /// The 2026-06 regression: an old matcher paired −500 (USD account) with
    /// +500 (CAD account). Equal magnitude across currencies is the automatic
    /// matcher's signature *and* provably wrong, so reconcile must unlink it.
    func test_reconcile_unlinksEqualMagnitudeCrossCurrencyPair() {
        let cadAccount = UUID()
        try! container.accountRepo.save(
            Account(id: cadAccount, createdAt: Date(), name: "TD Chequing",
                    type: .chequing, currency: "CAD", openingBalance: 0))
        let pairId = UUID()
        let usdOut = saveTxn(amount: "-500.00", account: accountA, pairId: pairId,
                             category: "TRANSFER_OUT_SAVINGS", transferSource: .auto)
        let cadIn = saveTxn(amount: "500.00", account: cadAccount, pairId: pairId,
                            category: "TRANSFER_IN_ACCOUNT_TRANSFER", transferSource: .auto)
        engine.reconcileTransferPairs()
        XCTAssertNil(fetch(usdOut.id)?.transferPairId)
        XCTAssertNil(fetch(cadIn.id)?.transferPairId)
    }

    /// Unequal magnitude is the manual matcher's fingerprint (cross-currency
    /// marks). Reconcile must never undo a deliberate manual pairing.
    func test_reconcile_preservesManualUnequalPair() {
        let pairId = UUID()
        let income = saveTxn(amount: "1415.76", account: accountA, pairId: pairId,
                             category: "INCOME_CONTRACTOR", transferSource: .manual)
        let out = saveTxn(amount: "-1000.00", account: accountB, pairId: pairId,
                          category: "TRANSFER_OUT_ACCOUNT_TRANSFER", transferSource: .manual)
        engine.reconcileTransferPairs()
        XCTAssertEqual(fetch(income.id)?.transferPairId, pairId, "a manual cross-amount pair must be left alone")
        XCTAssertEqual(fetch(out.id)?.transferPairId, pairId)
    }

    /// The 2026-07 regression behind the MCP agent's "silent no-op": a manual
    /// pairing of two equal-magnitude Plaid legs (a self-transfer whose inflow
    /// Plaid mislabeled INCOME_CONTRACTOR) has the auto-matcher's exact shape,
    /// and reconcile used to unlink it on the next sync. Provenance now
    /// protects it: manual pairs are only undone by an explicit unmark.
    func test_reconcile_preservesManualEqualMagnitudePlaidPair() {
        let pairId = UUID()
        let out = saveTxn(amount: "-3000.00", account: accountA, pairId: pairId,
                          category: "TRANSFER_OUT_ACCOUNT_TRANSFER", transferSource: .manual)
        let inflow = saveTxn(amount: "3000.00", account: accountB, pairId: pairId,
                             category: "INCOME_CONTRACTOR", transferSource: .manual)
        engine.reconcileTransferPairs()
        XCTAssertEqual(fetch(out.id)?.transferPairId, pairId,
                       "a manual pair must survive reconcile even in the auto-matcher's shape")
        XCTAssertEqual(fetch(inflow.id)?.transferPairId, pairId)
    }

    /// Pre-provenance rows (nil transferSource) can't prove they were
    /// auto-made, so rule 2 must leave them alone — migration 008 backfills
    /// them as manual for the same reason. Only orphan cleanup still applies.
    func test_reconcile_preservesLegacyPairWithoutProvenance() {
        let pairId = UUID()
        let out = saveTxn(amount: "-200.00", account: accountA, pairId: pairId,
                          category: "TRANSFER_OUT_WIRE")
        let inflow = saveTxn(amount: "200.00", account: accountB, pairId: pairId,
                             category: "TRANSFER_IN_WIRE")
        engine.reconcileTransferPairs()
        XCTAssertEqual(fetch(out.id)?.transferPairId, pairId)
        XCTAssertEqual(fetch(inflow.id)?.transferPairId, pairId)
    }

    // MARK: - Removed path: no new orphans

    func test_removed_unpairsSurvivingLeg() throws {
        let pairId = UUID()
        let survivor = saveTxn(amount: "-300.00", account: accountA, pairId: pairId,
                               category: "TRANSFER_OUT_ACCOUNT_TRANSFER", plaidId: "keep",
                               transferSource: .auto)
        let doomed = saveTxn(amount: "300.00", account: accountB, pairId: pairId,
                             category: "TRANSFER_IN_ACCOUNT_TRANSFER", plaidId: "gone",
                             transferSource: .auto)

        _ = try engine.applyPage(page(removed: ["gone"]), rules: [])

        XCTAssertNil(fetch(doomed.id), "removed leg must be deleted")
        XCTAssertNotNil(fetch(survivor.id), "the other leg is real and must remain")
        XCTAssertNil(fetch(survivor.id)?.transferPairId, "survivor must be un-paired, not left orphaned")
        XCTAssertNil(fetch(survivor.id)?.transferSource)
    }
}

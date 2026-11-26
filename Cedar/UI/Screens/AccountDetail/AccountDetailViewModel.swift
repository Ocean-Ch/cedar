import SwiftUI

// MARK: - AccountDetailViewModel
// Backs the per-account ledger screen: every transaction on one account,
// scoped by a segment (all / spending & income / in / out / transfers), with
// the same row actions the Transactions screen offers (edit, delete, unmark
// transfer).

@Observable
final class AccountDetailViewModel {

    // MARK: - Scope

    /// Which slice of the account's ledger is on screen. `regular` is real
    /// spending/income (unpaired rows); `inflows`/`outflows` split it by
    /// direction; `transfers` is the paired legs of internal moves between
    /// the user's own accounts.
    enum Scope: Hashable {
        case all, regular, inflows, outflows, transfers
    }

    // MARK: - State

    let account: Account
    /// Live balance for the header. Seeded from the Accounts screen's map so
    /// the push renders instantly; refreshed on every `load()`.
    var liveBalance: Decimal
    var categoryMap: [UUID: Category] = [:]
    var accountMap: [UUID: Account] = [:]
    var scope: Scope = .all { didSet { resetPagination() } }
    /// Window for the header stats (delta, sparkline, in/out). Scopes only
    /// the header — the list below always shows the full ledger, narrowed by
    /// `scope`, so "All" keeps meaning all.
    var selectedRange: ChartRange = .oneMonth {
        didSet { recomputePeriodStats() }
    }
    /// Header stats for the selected range. Nil until the first load.
    private(set) var periodStats: AccountPeriodStats?
    var isLoading = false
    var errorMessage: String? = nil

    /// Every transaction on this account, repo order (newest first).
    private(set) var accountTransactions: [Transaction] = []
    /// Whole-ledger set, kept so transfer popovers can resolve counter-legs
    /// that live in *other* accounts.
    private var allTransactions: [Transaction] = []
    /// This account's daily market values — empty for a ledger account.
    private var valueSnapshots: [AccountValueSnapshot] = []
    /// Positions, for a brokerage linked through Plaid Investments.
    private(set) var holdings: GetAccountHoldingsUseCase.Output = .empty

    /// The balance follows the market (see `AccountBalanceCalculator`); the
    /// ledger only holds the deposits Cedar recorded.
    var isMarketValued: Bool { !valueSnapshots.isEmpty }

    // MARK: - Scope filtering

    var allCount: Int { accountTransactions.count }
    var transferCount: Int { accountTransactions.count { $0.transferPairId != nil } }
    var regularCount: Int { allCount - transferCount }
    var inflowCount: Int { accountTransactions.count { $0.transferPairId == nil && $0.amount > 0 } }
    var outflowCount: Int { accountTransactions.count { $0.transferPairId == nil && $0.amount < 0 } }

    /// The account's rows narrowed to the active scope — pagination reads
    /// from this, so counts and "Showing X of Y" always agree with the pills.
    /// In/Out slice by raw amount sign over unpaired rows only — they are
    /// sub-slices of `regular`, so on a credit account "In" means refunds and
    /// non-transfer payments, not the transfer legs the PAID chip folds in.
    var scopedTransactions: [Transaction] {
        switch scope {
        case .all:       accountTransactions
        case .regular:   accountTransactions.filter { $0.transferPairId == nil }
        case .inflows:   accountTransactions.filter { $0.transferPairId == nil && $0.amount > 0 }
        case .outflows:  accountTransactions.filter { $0.transferPairId == nil && $0.amount < 0 }
        case .transfers: accountTransactions.filter { $0.transferPairId != nil }
        }
    }

    // MARK: - Pagination

    private let pageSize = 20
    var loadedCount = 20

    var displayedTransactions: [Transaction] {
        Array(scopedTransactions.prefix(loadedCount))
    }

    var hasMore: Bool { loadedCount < scopedTransactions.count }
    var totalCount: Int { scopedTransactions.count }

    // MARK: - Use Cases

    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let getAccountBalanceUseCase: GetAccountBalanceUseCase
    private let deleteTransactionUseCase: DeleteTransactionUseCase
    private let unmarkTransferUseCase: UnmarkTransferUseCase
    private let getAccountValueHistoryUseCase: GetAccountValueHistoryUseCase
    private let getAccountHoldingsUseCase: GetAccountHoldingsUseCase
    /// Held so a row can spin up the shared transaction editor
    /// (`NewTransactionViewModel`), matching the Transactions screen.
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer, account: Account, liveBalance: Decimal) {
        self.container = container
        self.account = account
        self.liveBalance = liveBalance
        self.getTransactionsUseCase = container.getTransactions
        self.getCategoriesUseCase = container.getCategories
        self.getAccountsUseCase = container.getAccounts
        self.getAccountBalanceUseCase = container.getAccountBalance
        self.deleteTransactionUseCase = container.deleteTransaction
        self.unmarkTransferUseCase = container.unmarkTransfer
        self.getAccountValueHistoryUseCase = container.getAccountValueHistory
        self.getAccountHoldingsUseCase = container.getAccountHoldings
    }

    // MARK: - Row actions

    func makeEditViewModel(for transaction: Transaction) -> NewTransactionViewModel {
        NewTransactionViewModel(container: container, editing: transaction)
    }

    /// Counter-leg(s) of `source`'s transfer for the badge popover. Resolved
    /// against the whole ledger — the partner leg lives in another account.
    func pairedLegs(for source: Transaction) -> [TransferLegDisplay] {
        TransferLegDisplay.legs(for: source, among: allTransactions, accountMap: accountMap)
    }

    /// Deletes a transaction (both legs, when it's a transfer — see
    /// `DeleteTransactionUseCase`) and reloads.
    @MainActor
    func deleteTransaction(_ id: UUID) {
        do {
            try deleteTransactionUseCase.execute(.init(id: id))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Splits a transfer back into ordinary spending/income and reloads so
    /// the scope counts and list reflect the change.
    @MainActor
    func unmarkTransfer(_ id: UUID) {
        do {
            try unmarkTransferUseCase.execute(.init(id: id))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Backfill notice

    /// Explanation for a bank-linked account whose ledger is empty, or nil
    /// when there's nothing to explain (manual account, or rows already
    /// present).
    ///
    /// An account linked to an existing connection starts out with a correct
    /// balance and no transactions: Plaid re-runs its transaction pull when an
    /// Item's account selection changes, and that history only lands on a
    /// later sync. Drift reads as zero throughout, because the opening balance
    /// was seeded from the bank's figure — so nothing else on screen hints
    /// that data is still coming. Without this the page just looks wrong.
    @MainActor
    var backfillNotice: String? {
        // A brokerage has no history to wait for — its ledger only ever
        // holds the deposits Cedar records.
        guard accountTransactions.isEmpty, !isMarketValued,
              let info = container.bankSyncCoordinator.syncedAccountInfoByCedarId[account.id]
        else { return nil }

        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let linked = formatter.localizedString(for: info.linkedAt, relativeTo: Date())
        return "Linked to \(info.institutionName) \(linked). \(info.institutionName) hasn't sent this account's history yet — newly linked accounts can take a while to backfill, and it arrives on a later sync. The balance above is already up to date."
    }

    // MARK: - Reconcile

    /// What a reconcile launched from this account would actually touch.
    /// Reconcile is a per-*connection* operation, so an entry point on a
    /// single account has to be honest that it recalculates every account at
    /// that institution — this carries the name and count the confirm needs.
    struct ReconcileScope: Equatable {
        let connectionId: UUID
        let institutionName: String
        let linkedAccountCount: Int
    }

    /// Reconcile scope for this account, or nil when it isn't Plaid-linked —
    /// which is what gates the Reconcile control. Manual accounts have no
    /// bank to reconcile against. Resolved on demand rather than stored in a
    /// property so `init` stays off the main actor (the coordinator is
    /// `@MainActor`, the initializer's other dependencies aren't).
    @MainActor
    var reconcileScope: ReconcileScope? {
        // Reconcile rewrites ledger opening balances; a market-valued
        // account's balance comes from the brokerage, so there is nothing
        // for it to do.
        guard !isMarketValued else { return nil }
        let bankSync = container.bankSyncCoordinator
        guard let info = bankSync.syncedAccountInfoByCedarId[account.id] else { return nil }
        return ReconcileScope(
            connectionId: info.connectionId,
            institutionName: info.institutionName,
            linkedAccountCount: bankSync.linkedAccountsByConnection[info.connectionId]?.count ?? 1
        )
    }

    /// How this account's balance compares with what its bank reported at
    /// the last sync. Nil when there's nothing to say: a manual account, a
    /// brokerage, one still waiting on its first history, or a balance that
    /// matches and wasn't just reconciled.
    struct BankCheck: Equatable {
        enum State: Equatable {
            /// Cedar's balance differs from the bank's by `difference`
            /// (Cedar − bank).
            case mismatch(bankBalance: Decimal, difference: Decimal, asOf: Date?)
            /// A Reconcile just ran; `detail` says what it did here.
            case reconciled(detail: String)
        }
        let state: State
        let scope: ReconcileScope
    }

    @MainActor
    var bankCheck: BankCheck? {
        guard let scope = reconcileScope, backfillNotice == nil else { return nil }
        let bankSync = container.bankSyncCoordinator
        guard let info = bankSync.syncedAccountInfoByCedarId[account.id] else { return nil }

        if let bank = info.bankBalance {
            let difference = liveBalance - bank
            if abs(difference) >= Decimal(string: "0.01")! {
                return BankCheck(
                    state: .mismatch(bankBalance: bank, difference: difference, asOf: info.bankBalanceAt),
                    scope: scope)
            }
        }

        // Matches — say so only right after a Reconcile, as its answer; a
        // standing "all good" line would be noise on every visit.
        guard let note = bankSync.reconcileNotes[scope.connectionId],
              let connection = bankSync.connections.first(where: { $0.id == scope.connectionId }),
              connection.lastSyncedAt.map({ $0 <= note.at.addingTimeInterval(1) }) ?? true
        else { return nil }
        let detail: String
        if let moved = note.adjusted.first(where: { $0.accountId == account.id }) {
            detail = "Moved this balance by \(BankSyncCoordinator.ReconcileNote.signed(moved.change, moved.currency)) to match \(scope.institutionName). Your transactions weren't touched."
        } else {
            detail = "This balance already matched \(scope.institutionName) — nothing needed to change."
        }
        return BankCheck(state: .reconciled(detail: detail), scope: scope)
    }

    /// True while a sync or reconcile is in flight anywhere — both write the
    /// same `syncStatus`. Drives the control's spinner and disabled state.
    @MainActor
    var isReconciling: Bool {
        let bankSync = container.bankSyncCoordinator
        return !bankSync.reconcilingConnectionIds.isEmpty
            || bankSync.connections.contains { $0.syncStatus == .syncing }
    }

    /// Recalculate balances for the connection behind `scope`, then reload so
    /// the corrected figure lands in the header. Mirrors the Settings entry
    /// point — same coordinator call, same `syncStatus` spinner.
    @MainActor
    func reconcileBalances(scope: ReconcileScope) {
        let bankSync = container.bankSyncCoordinator
        guard let connection = bankSync.connections.first(where: { $0.id == scope.connectionId })
        else { return }
        // Await the reconcile itself, then reload so the corrected balance
        // and the notice's answer land together. (Polling `syncStatus`
        // reloaded before the new balances were written.)
        Task { [weak self] in
            await bankSync.reconcileBalancesNow(connection: connection)
            self?.load()
        }
    }

    // MARK: - Load

    @MainActor
    func load() {
        isLoading = true
        errorMessage = nil
        do {
            allTransactions = try getTransactionsUseCase.execute(filter: TransactionFilter())
            accountTransactions = allTransactions.filter { $0.accountId == account.id }
            liveBalance = try getAccountBalanceUseCase.execute(.init(id: account.id))
            let cats = try getCategoriesUseCase.execute(.init(includeSystem: true, parentId: nil))
            categoryMap = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, $0) })
            let accs = try getAccountsUseCase.execute()
            accountMap = Dictionary(uniqueKeysWithValues: accs.map { ($0.id, $0) })
            valueSnapshots = try getAccountValueHistoryUseCase.execute()
                .filter { $0.accountId == account.id }
            holdings = try getAccountHoldingsUseCase.execute(accountId: account.id)
            recomputePeriodStats()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    @MainActor
    func loadMore() {
        loadedCount += pageSize
    }

    private func resetPagination() {
        loadedCount = pageSize
    }

    // MARK: - Header stats

    /// Rebuild the header's stat block. Called after load and whenever
    /// `selectedRange` changes — pure math over cached rows, no refetch.
    private func recomputePeriodStats() {
        let now = Date()
        let windowStart = effectiveStartDate(for: selectedRange, referenceDate: now)
        periodStats = AccountPeriodStatsCalculator.make(
            liveBalance: liveBalance,
            transactions: accountTransactions,
            windowStart: windowStart,
            referenceDate: now,
            valueSnapshots: valueSnapshots
        )
    }

    /// Resolves the effective start of the window. For `.allTime` we clamp to
    /// this account's earliest transaction so the sparkline shows real
    /// history, not invented zeros before the first entry.
    private func effectiveStartDate(for range: ChartRange, referenceDate: Date) -> Date {
        if let floor = range.lowerBoundDate(from: referenceDate) {
            return floor
        }
        let earliest = (accountTransactions.map(\.date) + valueSnapshots.map(\.date)).min()
        return earliest ?? referenceDate
    }

    // MARK: - Header formatting

    var sparklinePoints: [Double] { periodStats?.sparkline ?? [] }

    /// Pre-formatted header figures, mirroring the account card's vocabulary
    /// (same tuple shape as `AccountsViewModel.display`). Formats in the
    /// account's own currency. Chip folding (credit counts inbound transfers
    /// as "paid") lives in `AccountPeriodStats.chipValues`.
    var headerDisplay: (
        inflow: String?,
        outflow: String?,
        transfersIn: String?,
        transfersOut: String?,
        delta: (label: String, isPositive: Bool)?
    ) {
        guard let stats = periodStats else { return (nil, nil, nil, nil, nil) }
        let chips = stats.chipValues(for: account.type)
        let inflow = formatCurrency(chips.inflow)
        let outflow = formatCurrency(chips.outflow)
        // Transfer chips surface only when non-zero — an always-on $0 chip
        // would be noise. Gross per direction, never netted.
        let transfersIn = chips.transfersIn == 0 ? nil : formatCurrency(chips.transfersIn)
        let transfersOut = chips.transfersOut == 0 ? nil : formatCurrency(chips.transfersOut)
        let delta: (String, Bool)?
        if let pct = stats.percentChange {
            let sign = pct >= 0 ? "+" : ""
            delta = ("\(sign)\(String(format: "%.1f", pct))%", pct >= 0)
        } else {
            delta = nil
        }
        return (inflow, outflow, transfersIn, transfersOut, delta)
    }

    private func formatCurrency(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).doubleValue
            .formatted(.currency(code: account.currency).precision(.fractionLength(0)))
    }

    // MARK: - Holdings formatting

    /// One position, pre-formatted for the holdings list.
    struct HoldingDisplay: Identifiable {
        let id: UUID
        /// Ticker when the brokerage has one, else the security name.
        let symbol: String
        /// The security name under the ticker; nil when it would repeat `symbol`.
        let name: String?
        /// "12.5 sh × $241.10" — nil for cash, where it says nothing.
        let quantityLine: String?
        let value: String
        /// "+$1,204 · +8.2%" against cost basis; nil without one.
        let gain: (label: String, isPositive: Bool)?
        /// Share of the account, 0…1, for the weight bar.
        let weight: Double
        let weightLabel: String
    }

    var holdingDisplays: [HoldingDisplay] {
        holdings.holdings.map { holding in
            let isCash = holding.securityType == "cash"
            let symbol = holding.ticker?.isEmpty == false ? holding.ticker! : holding.name
            let quantity = NSDecimalNumber(decimal: holding.quantity).doubleValue
                .formatted(.number.precision(.fractionLength(0...4)))
            let weight = NSDecimalNumber(decimal: holdings.weight(of: holding)).doubleValue
            return HoldingDisplay(
                id: holding.id,
                symbol: symbol,
                name: symbol == holding.name ? nil : holding.name,
                quantityLine: isCash ? nil : "\(quantity) × \(formatPrice(holding.price, currency: holding.currency))",
                value: formatPrice(holding.value, currency: holding.currency),
                gain: holding.costBasis.flatMap { gainDisplay(value: holding.value, cost: $0, currency: holding.currency) },
                weight: weight,
                weightLabel: weight.formatted(.percent.precision(.fractionLength(1)))
            )
        }
    }

    /// The holdings list's summary line: total gain against cost basis, and
    /// how fresh the prices are.
    var holdingsSummary: (gain: (label: String, isPositive: Bool)?, asOf: String?) {
        let gain = holdings.totalCostBasis.flatMap {
            gainDisplay(value: holdings.totalValue, cost: $0, currency: account.currency)
        }
        let asOf = holdings.asOf.map { "Prices as of \($0.formatted(date: .abbreviated, time: .omitted))" }
        return (gain, asOf)
    }

    private func gainDisplay(value: Decimal, cost: Decimal, currency: String) -> (label: String, isPositive: Bool)? {
        guard cost != 0 else { return nil }
        let gain = value - cost
        let pct = NSDecimalNumber(decimal: gain / cost).doubleValue
        let sign = gain >= 0 ? "+" : "−"
        let amount = formatPrice(abs(gain), currency: currency)
        let percent = abs(pct).formatted(.percent.precision(.fractionLength(1)))
        return ("\(sign)\(amount) · \(sign)\(percent)", gain >= 0)
    }

    private func formatPrice(_ value: Decimal, currency: String) -> String {
        NSDecimalNumber(decimal: value).doubleValue
            .formatted(.currency(code: currency).precision(.fractionLength(2)))
    }
}

// MARK: - Preview support

extension AccountDetailViewModel {
    @MainActor
    static var preview: AccountDetailViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let account = Account(
            id: UUID(), createdAt: .now, name: "Premier Checking",
            type: .chequing, currency: "USD", openingBalance: 42850
        )
        let vm = AccountDetailViewModel(container: container, account: account, liveBalance: 42850)

        let now = Date()
        let calendar = Calendar.current
        let pairId = UUID()
        vm.accountTransactions = [
            Transaction(
                id: UUID(), createdAt: now, accountId: account.id, amount: -124.50,
                date: calendar.date(byAdding: .day, value: -1, to: now)!,
                merchant: "Artisan Botany Supplies", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: account.id, amount: 3204.00,
                date: calendar.date(byAdding: .day, value: -3, to: now)!,
                merchant: "Dividend Payment: CEDR", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: account.id, amount: -5000,
                date: calendar.date(byAdding: .day, value: -5, to: now)!,
                merchant: "Transfer to High-Yield Reserve", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: pairId, isPending: false
            ),
        ]
        vm.accountMap = [account.id: account]
        vm.periodStats = AccountPeriodStats(
            sparkline: [41_900, 42_150, 42_050, 42_400, 42_300, 42_600, 42_850],
            inflow: 3_204, outflow: 5_213.50, transfersOut: 5_000, percentChange: 2.3
        )
        return vm
    }
}

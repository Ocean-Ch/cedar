import SwiftUI

// MARK: - AccountGroup
// Editorial grouping for the Accounts screen. Type-based sections give the
// page rhythm and frame each account in its role (cash you can spend, debt
// you owe, capital you've placed). Order is fixed top→bottom.

enum AccountGroup: String, CaseIterable, Identifiable {
    case cash, credit, investments

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .cash:        "Cash"
        case .credit:      "Credit"
        case .investments: "Investments"
        }
    }

    /// Maps an `AccountType` to its display group. Chequing / savings / cash
    /// all share the "Cash" rhythm because the user interacts with them the
    /// same way day-to-day.
    static func group(for type: AccountType) -> AccountGroup {
        switch type {
        case .chequing, .savings, .cash: .cash
        case .credit:                    .credit
        case .investment:                .investments
        }
    }
}

// MARK: - AccountPeriodStats
// Per-account stats scoped to the currently selected `ChartRange`. The view
// model recomputes these as a unit whenever the range changes so the cards
// can read everything from one source.

struct AccountPeriodStats {
    var sparkline: [Double]
    var inflow: Decimal
    var outflow: Decimal
    /// Signed net of internal transfers in the window (money moved between the
    /// user's own accounts). Shown as its own figure so IN/OUT keep meaning
    /// real spending/income while the balance still reconciles. Defaults to 0
    /// so preview fixtures need not supply it.
    var transfersNet: Decimal = 0
    /// Endpoint-to-endpoint % change across the window — nil when the start
    /// balance is zero (no meaningful denominator).
    var percentChange: Double?
}

// MARK: - AccountsViewModel

@Observable
final class AccountsViewModel {

    // MARK: - State

    var accounts: [Account] = []
    var transfers: [Transaction] = []
    var accountMap: [UUID: Account] = [:]
    var balanceMap: [UUID: Decimal] = [:]
    var transactionCountMap: [UUID: Int] = [:]
    /// Per-account stats for the selected range — sparkline, inflow,
    /// outflow, percent change. Recomputed on range change.
    var periodStatsMap: [UUID: AccountPeriodStats] = [:]
    /// Currently selected granularity for cards. Composition strip ignores
    /// this — the balance sheet is always a "now" snapshot.
    var selectedRange: ChartRange = .oneMonth {
        didSet { recomputePeriodStats() }
    }
    /// Optional group filter — `nil` shows every group, otherwise only the
    /// matching group's cards are rendered. Composition strip ignores this
    /// too (always shows the global balance sheet).
    var selectedGroupFilter: AccountGroup? = nil
    var isLoading = false
    var errorMessage: String? = nil

    /// Sum of every positive live balance. Sign-based — an overdrawn chequing
    /// account counts toward liabilities, not assets, regardless of type.
    var assetsTotal: Decimal = 0
    /// Sum of `|balance|` across accounts whose live balance is negative.
    var liabilitiesTotal: Decimal = 0
    /// Per-group asset breakdown. Empty groups omitted. Drives the composition
    /// strip's sub-segments + legend.
    var assetsByGroup: [(group: AccountGroup, amount: Decimal)] = []
    /// Per-group liability breakdown. Same structure as `assetsByGroup`.
    var liabilitiesByGroup: [(group: AccountGroup, amount: Decimal)] = []
    /// Display currency for the composition strip. We pick the most common
    /// currency across the user's accounts and use that — Cedar is single
    /// currency in practice today, so this just resolves the empty case
    /// gracefully.
    var primaryCurrency: String = "USD"

    var hasAccounts: Bool { !accounts.isEmpty }

    /// Accounts bucketed by `AccountGroup` in display order. Empty groups are
    /// omitted so the page never renders a header with nothing under it.
    /// Honours `selectedGroupFilter` — when set, only the matching group
    /// surfaces.
    var groupedAccounts: [(group: AccountGroup, accounts: [Account])] {
        let visibleGroups: [AccountGroup]
        if let only = selectedGroupFilter {
            visibleGroups = [only]
        } else {
            visibleGroups = AccountGroup.allCases
        }
        return visibleGroups.compactMap { group in
            let items = accounts.filter { AccountGroup.group(for: $0.type) == group }
            return items.isEmpty ? nil : (group, items)
        }
    }

    /// True when the user has narrowed the view to a single group — the view
    /// uses this to suppress the in-page group heading (the active filter
    /// pill already announces what's on screen).
    var isFiltered: Bool { selectedGroupFilter != nil }

    /// Bucketed transactions, kept in memory so range changes only need to
    /// recompute period stats — no new fetches.
    private var transactionsByAccount: [UUID: [Transaction]] = [:]

    // MARK: - Use Cases

    private let getAccountsUseCase: GetAccountsUseCase
    private let getAccountBalanceUseCase: GetAccountBalanceUseCase
    private let getTransactionsUseCase: GetTransactionsUseCase
    private let updateAccountUseCase: UpdateAccountUseCase
    private let deleteAccountUseCase: DeleteAccountUseCase
    private let deleteTransactionUseCase: DeleteTransactionUseCase
    private let unmarkTransferUseCase: UnmarkTransferUseCase
    /// Held so the Transfers section can spin up a transaction editor
    /// (`NewTransactionViewModel`), matching the Transactions screen.
    private let container: DependencyContainer

    /// Bank Sync shared coordinator. Optional only so the in-memory
    /// previews can omit it — at runtime the container always supplies
    /// one. View reads `bankSync?.connections` / `bankSync?.phase` to
    /// drive the Sync Banks button visibility + spinner.
    let bankSync: BankSyncCoordinator?

    /// Soft cap on sparkline samples so a 5-year window doesn't render 1,800
    /// micro-points. The card's sparkline frame is ~150pt wide; ~60 samples
    /// keep the silhouette smooth without over-detailing.
    private let maxSparklineSamples = 60

    // MARK: - Init

    @MainActor
    init(container: DependencyContainer) {
        self.getAccountsUseCase = container.getAccounts
        self.getAccountBalanceUseCase = container.getAccountBalance
        self.getTransactionsUseCase = container.getTransactions
        self.updateAccountUseCase = container.updateAccount
        self.deleteAccountUseCase = container.deleteAccount
        self.deleteTransactionUseCase = container.deleteTransaction
        self.unmarkTransferUseCase = container.unmarkTransfer
        self.bankSync = container.bankSyncCoordinator
        self.container = container
    }

    // MARK: - Bank Sync

    /// True when at least one Plaid institution is connected — drives
    /// whether the "Sync Banks" button surfaces on the Accounts page at
    /// all. No connections, no button.
    @MainActor
    var hasBankConnections: Bool { (bankSync?.connections.isEmpty ?? true) == false }

    /// True while any per-connection sync is running (either spawned from
    /// here or from Settings — both write to the same `syncStatus`).
    @MainActor
    var isSyncingBanks: Bool {
        guard let bankSync else { return false }
        return bankSync.connections.contains { $0.syncStatus == .syncing }
    }

    /// True while no bank is connected yet — drives the "Connect your bank"
    /// onboarding card. Hidden once the first institution is linked (and
    /// always hidden in previews, which carry no coordinator).
    @MainActor
    var showBankOnboarding: Bool {
        guard let bankSync else { return false }
        return bankSync.connections.isEmpty
    }

    /// "Connect Bank" entry — first institution runs the credentials → Link →
    /// mapping flow; subsequent ones skip straight to Link. The shared
    /// coordinator drives the sheets, hosted via `.bankSyncFlow` on the view.
    @MainActor
    func connectBank() {
        guard let bankSync else { return }
        if bankSync.connections.isEmpty {
            bankSync.startFirstTimeSetup()
        } else {
            bankSync.startConnectAnother()
        }
    }

    /// Sync descriptor for an account's "synced · {institution}" badge, or
    /// nil when the account isn't backed by a Plaid link.
    @MainActor
    func syncedInfo(for accountId: UUID) -> BankSyncCoordinator.SyncedAccountInfo? {
        bankSync?.syncedAccountInfoByCedarId[accountId]
    }

    /// Begin unlinking a synced account from its bank (badge → confirm alert).
    @MainActor
    func requestUnlinkSynced(accountId: UUID) {
        bankSync?.requestUnlinkForAccount(cedarAccountId: accountId)
    }

    /// True while a connect/credentials/Link/mapping/sync flow is running.
    /// The view reloads when this falls back to false so freshly-linked
    /// accounts and badges appear without a manual refresh.
    @MainActor
    var isBankFlowActive: Bool {
        guard let phase = bankSync?.phase else { return false }
        return phase != .idle
    }

    /// Trigger a "Sync Now" across every connection, then reload the
    /// Accounts view so balances and transaction counts reflect the new
    /// transactions. The coordinator handles the actual Plaid calls.
    @MainActor
    func syncBankAccounts() {
        guard let bankSync else { return }
        bankSync.syncAllOnLaunch()
        // Reload after a short grace period so the freshly-imported
        // transactions are in the ledger by the time we recompute. The
        // coordinator's sync runs concurrently; if it's still going when
        // load() fires, the user can tap again or wait for the next
        // launch — additive syncs are safe to repeat.
        Task { [weak self] in
            // Poll until isSyncingBanks goes false, capped at ~30s so a
            // hung sync doesn't leave the view stale forever.
            for _ in 0..<60 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self else { return }
                if !self.isSyncingBanks { break }
            }
            await MainActor.run { [weak self] in
                self?.load()
            }
        }
    }

    // MARK: - Edit / Delete

    /// Ledger drill-in for a tapped card. Seeds the live balance so the
    /// pushed header renders without waiting for the detail's own load.
    func makeAccountDetailViewModel(for account: Account) -> AccountDetailViewModel {
        AccountDetailViewModel(
            container: container,
            account: account,
            liveBalance: balanceMap[account.id] ?? account.openingBalance
        )
    }

    func makeEditViewModel(for account: Account) -> EditAccountViewModel {
        EditAccountViewModel(
            account: account,
            liveBalance: balanceMap[account.id] ?? account.openingBalance,
            updateAccountUseCase: updateAccountUseCase
        )
    }

    @MainActor
    func deleteAccount(_ id: UUID) {
        do {
            try deleteAccountUseCase.execute(.init(id: id))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Transfers

    /// Counter-leg(s) of `source`'s transfer for the badge popover. Both legs of
    /// any pair already sit in `transfers` (every `transferPairId != nil` row),
    /// so that set is the candidate pool.
    func pairedLegs(for source: Transaction) -> [TransferLegDisplay] {
        TransferLegDisplay.legs(for: source, among: transfers, accountMap: accountMap)
    }

    /// Editor for a transfer row in the Transfers section — same sheet the
    /// Transactions screen uses, so a transfer can be edited in place here too.
    func makeTransactionEditViewModel(for transaction: Transaction) -> NewTransactionViewModel {
        NewTransactionViewModel(container: container, editing: transaction)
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

    /// Splits a transfer back into ordinary spending/income and reloads so the
    /// Transfers section, cards, and composition all reflect the change.
    @MainActor
    func unmarkTransfer(_ id: UUID) {
        do {
            try unmarkTransferUseCase.execute(.init(id: id))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Load

    @MainActor
    func load() {
        isLoading = true
        errorMessage = nil
        do {
            try loadAccounts()
            try loadTransactionsAndBalances()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Private helpers

    @MainActor
    private func loadAccounts() throws {
        accounts = try getAccountsUseCase.execute()
        accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
    }

    /// Loads transactions, live balances, and composition totals. Per-period
    /// stats are then derived from the cached transaction bucket so changing
    /// the range later doesn't refetch anything.
    @MainActor
    private func loadTransactionsAndBalances() throws {
        let all = try getTransactionsUseCase.execute(filter: TransactionFilter())
        transfers = all.filter { $0.transferPairId != nil }
        transactionCountMap = all.reduce(into: [UUID: Int]()) { counts, tx in
            counts[tx.accountId, default: 0] += 1
        }
        balanceMap = try getAccountBalanceUseCase.executeAll()
        transactionsByAccount = Dictionary(grouping: all, by: { $0.accountId })

        recomputeComposition()
        recomputePeriodStats()
    }

    /// Sign-based asset/liability split, also bucketed by `AccountGroup` so
    /// the composition strip can render per-group sub-segments + legend.
    /// Resolved at load time so the view reads from cached state.
    private func recomputeComposition() {
        var assetsByGroup: [AccountGroup: Decimal] = [:]
        var liabilitiesByGroup: [AccountGroup: Decimal] = [:]
        // Composition totals span every account, so convert each balance into
        // the display currency before bucketing — otherwise a CAD and a USD
        // account would be added as if they were the same unit. Conversion
        // preserves sign, so the asset/liability split is unaffected.
        let display = AppPreferences.displayCurrencyCode
        let converter = CurrencyConverter.shared
        for account in accounts {
            let rawBalance = balanceMap[account.id] ?? account.openingBalance
            let balance = converter.convert(rawBalance, from: account.currency, to: display)
            let group = AccountGroup.group(for: account.type)
            if balance > 0 {
                assetsByGroup[group, default: 0] += balance
            } else if balance < 0 {
                liabilitiesByGroup[group, default: 0] += -balance
            }
        }
        self.assetsByGroup = AccountGroup.allCases.compactMap { g in
            guard let v = assetsByGroup[g], v > 0 else { return nil }
            return (g, v)
        }
        self.liabilitiesByGroup = AccountGroup.allCases.compactMap { g in
            guard let v = liabilitiesByGroup[g], v > 0 else { return nil }
            return (g, v)
        }
        assetsTotal = self.assetsByGroup.reduce(0) { $0 + $1.amount }
        liabilitiesTotal = self.liabilitiesByGroup.reduce(0) { $0 + $1.amount }
        // Totals are now expressed in the display currency (balances converted
        // above), so the composition strip formats against that.
        primaryCurrency = display
    }

    /// Rebuild every per-account stat block from the cached transaction
    /// bucket. Called on initial load and whenever `selectedRange` changes.
    private func recomputePeriodStats() {
        let now = Date()
        let windowStart = effectiveStartDate(for: selectedRange, referenceDate: now)
        periodStatsMap = accounts.reduce(into: [UUID: AccountPeriodStats]()) { dict, account in
            let live = balanceMap[account.id] ?? account.openingBalance
            let txs = transactionsByAccount[account.id] ?? []
            dict[account.id] = makePeriodStats(
                account: account,
                liveBalance: live,
                transactions: txs,
                windowStart: windowStart,
                referenceDate: now
            )
        }
    }

    /// Resolves the effective start date of the window. For `.allTime` we
    /// clamp to the earliest transaction across the whole ledger so the
    /// sparkline shows real history, not invented zeros before the first
    /// entry. Falls back to "now" if there's truly nothing.
    private func effectiveStartDate(for range: ChartRange, referenceDate: Date) -> Date {
        if let floor = range.lowerBoundDate(from: referenceDate) {
            return floor
        }
        let earliest = transactionsByAccount.values
            .flatMap { $0 }
            .map(\.date)
            .min()
        return earliest ?? referenceDate
    }

    /// Build the sparkline + inflow/outflow + percent change for a single
    /// account inside `[windowStart, referenceDate]`. Sparkline samples are
    /// taken at evenly spaced end-of-day cutoffs; balance at each cutoff is
    /// the live balance minus transactions that landed after that cutoff.
    private func makePeriodStats(
        account: Account,
        liveBalance: Decimal,
        transactions: [Transaction],
        windowStart: Date,
        referenceDate: Date
    ) -> AccountPeriodStats {
        // Inflow / outflow over the window (posted only), the balance the
        // account already held at the window start, and the net internal
        // transfers. Transfers are always broken out on the card (hence
        // `includeTransfersInFlows: false` regardless of the household setting)
        // so IN/OUT read as real spending/income. Shared with the debug API so
        // the card and the introspection endpoint never disagree.
        let flows = AccountFlowsCalculator.flows(
            liveBalance: liveBalance,
            transactions: transactions,
            windowStart: windowStart,
            referenceDate: referenceDate,
            includeTransfersInFlows: false
        )
        let inflow = flows.inflow
        let outflow = flows.outflow
        let startBalance = flows.startBalance

        // Percent change endpoint-to-endpoint. Guard against zero-denominator
        // edge cases (brand-new account, exactly-zero opening balance).
        let percentChange: Double?
        if startBalance == 0 {
            percentChange = nil
        } else {
            let startD = NSDecimalNumber(decimal: startBalance).doubleValue
            let liveD = NSDecimalNumber(decimal: liveBalance).doubleValue
            let pct = (liveD - startD) / abs(startD) * 100
            percentChange = pct.isFinite ? pct : nil
        }

        let sparkline = makeSparkline(
            liveBalance: liveBalance,
            transactions: transactions,
            from: windowStart,
            to: referenceDate
        )

        return AccountPeriodStats(
            sparkline: sparkline,
            inflow: inflow,
            outflow: outflow,
            transfersNet: flows.transfersNet,
            percentChange: percentChange
        )
    }

    /// Evenly sample `[windowStart, referenceDate]` and compute the balance
    /// at each sample by reversing the ledger: live − sum(transactions after
    /// the sample point). Capped at `maxSparklineSamples` so 5-year windows
    /// stay smooth without over-rendering.
    private func makeSparkline(
        liveBalance: Decimal,
        transactions: [Transaction],
        from start: Date,
        to end: Date
    ) -> [Double] {
        let totalSeconds = end.timeIntervalSince(start)
        guard totalSeconds > 0 else { return [NSDecimalNumber(decimal: liveBalance).doubleValue] }

        // Posted only, so the reversal lands on the same posted balance the card
        // headline shows (pending would make the latest sample disagree with it).
        let posted = transactions.posted
        let sampleCount = min(maxSparklineSamples, max(2, Int(totalSeconds / 86_400) + 1))
        let step = totalSeconds / Double(sampleCount - 1)

        return (0..<sampleCount).map { i in
            let t = start.addingTimeInterval(step * Double(i))
            // Transactions strictly after this sample point are the ones we
            // must subtract from the live balance to get the balance as of t.
            let afterT = posted
                .filter { $0.date > t }
                .reduce(Decimal.zero) { $0 + $1.amount }
            return NSDecimalNumber(decimal: liveBalance - afterT).doubleValue
        }
    }

    // MARK: - Formatting helpers

    /// Pre-formatted in/out / delta strings for the card. Returning a tuple
    /// keeps formatting logic out of the view and uses each account's own
    /// currency so multi-currency setups render correctly per row.
    func display(for account: Account) -> (
        inflow: String?,
        outflow: String?,
        transfers: (amount: String, inbound: Bool)?,
        delta: (label: String, isPositive: Bool)?
    ) {
        guard let stats = periodStatsMap[account.id] else { return (nil, nil, nil, nil) }
        // Always return formatted values (even $0) so every card renders the
        // flow row and keeps a consistent height across the grid.
        let inflow = formatCurrency(stats.inflow, code: account.currency)
        let outflow = formatCurrency(stats.outflow, code: account.currency)
        // Transfers surface only when there's a non-zero net move — an extra
        // chip on every card would be noise. Signed: inbound when positive.
        let transfers: (String, Bool)?
        if stats.transfersNet == 0 {
            transfers = nil
        } else {
            transfers = (formatCurrency(abs(stats.transfersNet), code: account.currency), stats.transfersNet > 0)
        }
        let delta: (String, Bool)?
        if let pct = stats.percentChange {
            let sign = pct >= 0 ? "+" : ""
            delta = ("\(sign)\(String(format: "%.1f", pct))%", pct >= 0)
        } else {
            delta = nil
        }
        return (inflow, outflow, transfers, delta)
    }

    private func formatCurrency(_ value: Decimal, code: String) -> String {
        NSDecimalNumber(decimal: value).doubleValue
            .formatted(.currency(code: code).precision(.fractionLength(0)))
    }

    // MARK: - Relative timestamp

    func relativeTimestamp(for transaction: Transaction) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(transaction.date) {
            return "Today, \(transaction.date.formatted(.dateTime.hour().minute()))"
        } else if calendar.isDateInYesterday(transaction.date) {
            return "Yesterday"
        } else {
            return transaction.date.formatted(.dateTime.month(.abbreviated).day())
        }
    }
}

// MARK: - Preview support

extension AccountsViewModel {
    @MainActor
    static var preview: AccountsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = AccountsViewModel(container: container)

        let now = Date()
        let acctId0 = UUID()
        let acctId1 = UUID()
        let acctId2 = UUID()
        vm.accounts = [
            Account(id: acctId0, createdAt: now, name: "Premier Checking",   type: .chequing,   currency: "USD", openingBalance: 42850),
            Account(id: acctId1, createdAt: now, name: "High-Yield Reserve",  type: .savings,    currency: "USD", openingBalance: 215400),
            Account(id: acctId2, createdAt: now, name: "Capital Brokerage",   type: .investment, currency: "USD", openingBalance: 1026252),
        ]
        vm.accountMap = Dictionary(uniqueKeysWithValues: vm.accounts.map { ($0.id, $0) })
        vm.balanceMap = Dictionary(uniqueKeysWithValues: vm.accounts.map { ($0.id, $0.openingBalance) })
        vm.transactionCountMap = [acctId0: 14, acctId1: 3, acctId2: 27]
        vm.assetsByGroup = [
            (.cash, 42850 + 215400),
            (.investments, 1026252),
        ]
        vm.liabilitiesByGroup = []
        vm.assetsTotal = 42850 + 215400 + 1026252
        vm.liabilitiesTotal = 0
        vm.primaryCurrency = "USD"
        vm.periodStatsMap = [
            acctId0: AccountPeriodStats(
                sparkline: [42_000, 42_200, 42_100, 42_400, 42_600, 42_500, 42_850],
                inflow: 5_400, outflow: 4_550, percentChange: 2.0
            ),
            acctId1: AccountPeriodStats(
                sparkline: [214_900, 215_000, 215_100, 215_200, 215_300, 215_400, 215_400],
                inflow: 500, outflow: 0, percentChange: 0.2
            ),
            acctId2: AccountPeriodStats(
                sparkline: [1_010_000, 1_014_500, 1_018_000, 1_021_300, 1_023_100, 1_025_000, 1_026_252],
                inflow: 16_252, outflow: 0, percentChange: 1.6
            ),
        ]

        let pairId = UUID()
        let calendar = Calendar.current
        vm.transfers = [
            Transaction(
                id: UUID(), createdAt: now, accountId: acctId0, amount: -5000,
                date: calendar.date(byAdding: .day, value: -2, to: now)!,
                merchant: "Transfer to High-Yield Reserve", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: pairId, isPending: false
            ),
        ]
        return vm
    }

    @MainActor
    static var emptyPreview: AccountsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = AccountsViewModel(container: container)
        vm.accounts = []
        vm.accountMap = [:]
        vm.transfers = []
        return vm
    }
}

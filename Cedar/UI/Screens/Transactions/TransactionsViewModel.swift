import SwiftUI

// MARK: - TransactionsViewModel
// Owns GetTransactionsUseCase with filter/pagination support.
// The in/out summary strip is derived locally from the filtered transaction set.

@Observable
final class TransactionsViewModel {

    // MARK: - State

    var transactions: [Transaction] = []
    var allTransactions: [Transaction] = []   // unfiltered — used for stat cards
    var categoryMap: [UUID: Category] = [:]
    var accountMap: [UUID: Account] = [:]
    /// Market-valued accounts — where an outflow can be recorded as a
    /// transfer in (see `BrokerageContribution`).
    var transferDestinations: [Account] = []
    var tags: [Tag] = []
    var isLoading = false
    var errorMessage: String? = nil

    // MARK: - Filter state
    // Changing what the list *means* restarts pagination (see `resetPagination`);
    // anything else that reloads — row actions like mark-seen or categorize —
    // must keep the user's "Load More" depth, so `loadTransactions` never resets.

    var filterDateOption: DateFilterOption? = nil { didSet { resetPagination() } }
    var filterCategoryId: UUID? = nil { didSet { resetPagination() } }
    var filterTagId: UUID? = nil { didSet { resetPagination() } }
    var searchText: String = "" { didSet { resetPagination() } }

    /// Whitespace-only input means "no search", not "match nothing".
    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isDateFilterActive: Bool { filterDateOption != nil }
    var isCategoryFilterActive: Bool { filterCategoryId != nil }
    var isTagFilterActive: Bool { filterTagId != nil }

    var dateFilterLabel: String { filterDateOption?.label ?? "All Dates" }

    var categoryFilterLabel: String {
        guard let id = filterCategoryId, let category = categoryMap[id] else { return "Category" }
        return category.name
    }

    var tagFilterLabel: String {
        guard let id = filterTagId, let tag = tags.first(where: { $0.id == id }) else { return "Tags" }
        return tag.name
    }

    // MARK: - Date filter presets

    /// Preset ranges for the date pill. Month/year-anchored (not rolling
    /// windows) so the label always names a period the user can point at on a
    /// calendar. The interval is recomputed on every load, so an active
    /// "This Month" filter stays correct across a month boundary.
    enum DateFilterOption: CaseIterable, Hashable {
        case thisMonth
        case lastMonth
        case lastThreeMonths
        case thisYear

        var label: String {
            switch self {
            case .thisMonth: "This Month"
            case .lastMonth: "Last Month"
            case .lastThreeMonths: "Last 3 Months"
            case .thisYear: "This Year"
            }
        }

        var interval: DateInterval? {
            let calendar = Calendar.current
            let now = Date()
            switch self {
            case .thisMonth:
                return calendar.dateInterval(of: .month, for: now)
            case .lastMonth:
                guard let anchor = calendar.date(byAdding: .month, value: -1, to: now) else { return nil }
                return calendar.dateInterval(of: .month, for: anchor)
            case .lastThreeMonths:
                guard let anchor = calendar.date(byAdding: .month, value: -2, to: now),
                      let start = calendar.dateInterval(of: .month, for: anchor)?.start else { return nil }
                return DateInterval(start: start, end: now)
            case .thisYear:
                return calendar.dateInterval(of: .year, for: now)
            }
        }
    }

    // MARK: - Filter selection

    @MainActor
    func selectDateFilter(_ option: DateFilterOption?) {
        filterDateOption = option
        load()
    }

    /// A specific category and the Uncategorized queue contradict each other
    /// (queue rows have no category), so picking one turns the queue off.
    @MainActor
    func selectCategoryFilter(_ id: UUID?) {
        if id != nil { isReviewFilterActive = false }
        filterCategoryId = id
        load()
    }

    @MainActor
    func selectTagFilter(_ id: UUID?) {
        filterTagId = id
        load()
    }

    /// Live search — reloads on every keystroke. The query is local SQLite,
    /// so no debounce is needed.
    @MainActor
    func setSearchText(_ text: String) {
        guard text != searchText else { return }
        searchText = text
        load()
    }

    // MARK: - Review queue (uncategorized transactions)

    /// The queue holds only *uncategorized* rows — auto-categorization is
    /// trusted, so categorized rows never queue. Two buckets: New (the user
    /// hasn't looked yet; `needsReview` is the unseen flag) and Seen
    /// (acknowledged, deliberately left uncategorized).
    enum ReviewSegment: Hashable {
        case unseen
        case seen
    }

    var isReviewFilterActive = false { didSet { resetPagination() } }
    var reviewSegment: ReviewSegment = .unseen { didSet { resetPagination() } }

    /// Transfers are excluded from the queue end-to-end — a paired leg is
    /// bookkeeping, not something to categorize.
    private func isQueueRow(_ tx: Transaction) -> Bool {
        tx.categoryId == nil && tx.transferPairId == nil
    }

    /// Whole-ledger counts (unaffected by date/category/tag filters). The chip
    /// shows the total so the Seen bucket stays reachable after the New one is
    /// cleared; the Dashboard nudge uses only `unseenCount`.
    var uncategorizedCount: Int {
        allTransactions.count(where: isQueueRow)
    }

    var unseenCount: Int {
        allTransactions.count { isQueueRow($0) && $0.needsReview }
    }

    var seenCount: Int {
        allTransactions.count { isQueueRow($0) && !$0.needsReview }
    }

    // MARK: - Pagination

    private let pageSize = 20
    var loadedCount = 20

    var displayedTransactions: [Transaction] {
        Array(transactions.prefix(loadedCount))
    }

    var hasMore: Bool { loadedCount < transactions.count }
    var totalCount: Int { transactions.count }

    // MARK: - Flow summary (derived from the filtered set)

    // Sums follow whatever the list currently shows — date/category/tag
    // filters, search, the review queue — so the strip answers "what does this
    // slice add up to". Matched internal transfers sum across all accounts
    // here, so counting both legs inflates both totals (e.g. a credit-card
    // payment shows as an outflow on chequing and a deposit on the card).
    // Excluded unless the user opts in via Settings
    // (`transfersIncludedInFlows`). External transfers stay unpaired and
    // always count.
    //
    // Both cards are net by category, like the category reports (`NetFlows`):
    // a payback filed under Dining Out lowers OUT rather than adding to IN.
    /// Each transaction's currency, resolved from its account. Amounts are
    /// accumulated per currency so the flow totals convert (or break out) rather
    /// than summing mixed currencies as one unit.
    private var currencyByAccount: [UUID: String] {
        accountMap.mapValues(\.currency)
    }

    private var netFlows: NetFlows.Totals {
        NetFlows.totals(
            transactions,
            kindByCategory: categoryMap.mapValues(\.kind),
            currencyByAccount: currencyByAccount,
            includeTransfers: AppPreferences.transfersIncludedInFlows
        )
    }

    var inflowTotal: String {
        MoneyFormat.aggregate(netFlows.inflow)
    }

    var outflowTotal: String {
        MoneyFormat.aggregate(netFlows.outflow)
    }

    /// Names the slice the header cards sum, mirroring the active filter
    /// labels ("This Month · Dining · “amazon”") so the cards visibly follow
    /// the pills. "All Time" when nothing is filtered.
    var flowScopeLabel: String {
        var parts: [String] = []
        if let option = filterDateOption { parts.append(option.label) }
        if let id = filterCategoryId, let category = categoryMap[id] { parts.append(category.name) }
        if let id = filterTagId, let tag = tags.first(where: { $0.id == id }) { parts.append(tag.name) }
        if !trimmedSearchText.isEmpty { parts.append("“\(trimmedSearchText)”") }
        if isReviewFilterActive { parts.append("Uncategorized") }
        return parts.isEmpty ? "All Time" : parts.joined(separator: " · ")
    }

    // MARK: - Use Cases

    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let getTagsUseCase: GetTagsUseCase
    private let deleteTransactionUseCase: DeleteTransactionUseCase
    private let updateTransactionUseCase: UpdateTransactionUseCase
    private let markTransferUseCase: MarkTransferUseCase
    private let unmarkTransferUseCase: UnmarkTransferUseCase
    private let markTransferToAccountUseCase: MarkTransferToAccountUseCase
    private let getAccountValueHistoryUseCase: GetAccountValueHistoryUseCase
    private let markSeenUseCase: MarkSeenUseCase
    private let container: DependencyContainer

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getTransactionsUseCase = container.getTransactions
        self.getCategoriesUseCase = container.getCategories
        self.getAccountsUseCase = container.getAccounts
        self.getTagsUseCase = container.getTags
        self.deleteTransactionUseCase = container.deleteTransaction
        self.updateTransactionUseCase = container.updateTransaction
        self.markTransferUseCase = container.markTransfer
        self.unmarkTransferUseCase = container.unmarkTransfer
        self.markTransferToAccountUseCase = container.markTransferToAccount
        self.getAccountValueHistoryUseCase = container.getAccountValueHistory
        self.markSeenUseCase = container.markSeen
    }

    // MARK: - Edit / Delete

    func makeEditViewModel(for transaction: Transaction) -> NewTransactionViewModel {
        NewTransactionViewModel(container: container, editing: transaction)
    }

    /// "Always categorize like this…" — a rule editor pre-filled from a row
    /// (merchant condition, current category as the action).
    func makeRuleEditorViewModel(seed transaction: Transaction) -> RuleEditorViewModel {
        RuleEditorViewModel(container: container, seedTransaction: transaction)
    }

    @MainActor
    func deleteTransaction(_ id: UUID) {
        do {
            try deleteTransactionUseCase.execute(.init(id: id))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Review queue actions

    /// All categories, alphabetical — the row-level "categorize as…" picker.
    var sortedCategories: [Category] {
        categoryMap.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// All tags, alphabetical — the Tags filter pill menu.
    var sortedTags: [Tag] {
        tags.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    @MainActor
    func toggleReviewFilter() {
        isReviewFilterActive.toggle()
        if isReviewFilterActive {
            // Mirror of selectCategoryFilter: the queue and a specific
            // category can't both match, so the queue wins.
            filterCategoryId = nil
            normalizeReviewSegment()
        }
        load()
    }

    /// Deep-link entry (Dashboard nudge): force the filter on and land on the
    /// bucket that has something in it.
    @MainActor
    func activateReviewFilter() {
        isReviewFilterActive = true
        filterCategoryId = nil
        load()
        normalizeReviewSegment()
        load()
    }

    /// Default to New (the bucket that asks for attention); fall through to
    /// Seen when nothing new is waiting.
    private func normalizeReviewSegment() {
        reviewSegment = (unseenCount == 0 && seenCount > 0) ? .seen : .unseen
    }

    @MainActor
    func selectReviewSegment(_ segment: ReviewSegment) {
        reviewSegment = segment
        load()
    }

    /// Acknowledge without categorizing — moves the row to the Seen bucket.
    @MainActor
    func markSeen(_ id: UUID) {
        do {
            try markSeenUseCase.execute(.init(ids: [id]))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Bulk-acknowledge every new row matching the current filters (the whole
    /// filtered set, not just the loaded page).
    @MainActor
    func markAllSeen() {
        do {
            let ids = transactions
                .filter { isQueueRow($0) && $0.needsReview }
                .map(\.id)
            try markSeenUseCase.execute(.init(ids: ids))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// One-tap categorize from the queue (or any row): direct user intent, so
    /// the update use case stamps `manual` and clears the review flag.
    @MainActor
    func assignCategory(_ categoryId: UUID, to id: UUID) {
        do {
            _ = try updateTransactionUseCase.execute(.init(id: id, categoryId: categoryId))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Transfer pairing

    /// Candidate counter-legs for pairing `source` as a transfer: opposite sign,
    /// a different account (or, in the same account, an exact reversal such as
    /// a returned card payment), not already part of a transfer, and posting
    /// within two weeks. Nearest by date first, so the likeliest match sits on top.
    func transferCandidates(for source: Transaction) -> [Transaction] {
        let window: TimeInterval = 14 * 24 * 60 * 60
        return allTransactions
            .filter { candidate in
                candidate.id != source.id
                    && candidate.transferPairId == nil
                    && (candidate.accountId != source.accountId
                        || MarkTransferUseCase.isReversal(candidate, source))
                    && (candidate.amount < 0) != (source.amount < 0)
                    && abs(candidate.date.timeIntervalSince(source.date)) <= window
            }
            .sorted { abs($0.date.timeIntervalSince(source.date)) < abs($1.date.timeIntervalSince(source.date)) }
    }

    /// Resolves the counter-leg(s) of `source`'s transfer for the inspection
    /// popover. Empty when `source` isn't a transfer or its partner is gone (an
    /// orphan the reconcile pass clears on next sync).
    func pairedLegs(for source: Transaction) -> [TransferLegDisplay] {
        TransferLegDisplay.legs(for: source, among: allTransactions, accountMap: accountMap)
    }

    @MainActor
    func markTransfer(_ firstId: UUID, _ secondId: UUID) {
        do {
            try markTransferUseCase.execute(.init(firstId: firstId, secondId: secondId))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Market-valued accounts `source` can be recorded as moving into: only
    /// for money going out, never its own account, and same currency.
    func transferDestinations(for source: Transaction) -> [Account] {
        guard source.amount < 0, source.transferPairId == nil else { return [] }
        let currency = accountMap[source.accountId]?.currency
        return transferDestinations.filter {
            $0.id != source.accountId && (currency == nil || $0.currency == currency)
        }
    }

    @MainActor
    func markTransfer(_ id: UUID, toAccount accountId: UUID) {
        do {
            try markTransferToAccountUseCase.execute(.init(transactionId: id, toAccountId: accountId))
            load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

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
            try loadTransactions()
            try loadCategories()
            try loadAccounts()
            try loadTags()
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

    // MARK: - Private helpers

    @MainActor
    private func loadTransactions() throws {
        allTransactions = try getTransactionsUseCase.execute(filter: TransactionFilter())
        let filter = TransactionFilter(
            categoryId: filterCategoryId,
            tagId: filterTagId,
            interval: filterDateOption?.interval,
            needsReview: isReviewFilterActive ? (reviewSegment == .unseen) : nil,
            isUncategorized: isReviewFilterActive ? true : nil,
            searchText: trimmedSearchText.isEmpty ? nil : trimmedSearchText
        )
        transactions = try getTransactionsUseCase.execute(filter: filter)
        if isReviewFilterActive {
            // The repo filter can't express "not a transfer"; the queue
            // excludes paired legs end-to-end.
            transactions.removeAll { $0.transferPairId != nil }
        }
    }

    @MainActor
    private func loadCategories() throws {
        let cats = try getCategoriesUseCase.execute(.init(includeSystem: true, parentId: nil))
        categoryMap = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, $0) })
    }

    @MainActor
    private func loadAccounts() throws {
        let accs = try getAccountsUseCase.execute()
        accountMap = Dictionary(uniqueKeysWithValues: accs.map { ($0.id, $0) })
        transferDestinations = BrokerageContribution.destinations(
            accounts: accs, valueSnapshots: try getAccountValueHistoryUseCase.execute())
    }

    @MainActor
    private func loadTags() throws {
        tags = try getTagsUseCase.execute()
    }
}

// MARK: - Preview support

extension TransactionsViewModel {
    static var preview: TransactionsViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = TransactionsViewModel(container: container)

        let now = Date()
        let calendar = Calendar.current
        let mockTxns: [Transaction] = [
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: -124.50,
                date: calendar.date(byAdding: .day, value: -1, to: now)!,
                merchant: "Artisan Botany Supplies", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: 3204.00,
                date: calendar.date(byAdding: .day, value: -3, to: now)!,
                merchant: "Dividend Payment: CEDR", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: -2410.00,
                date: calendar.date(byAdding: .day, value: -5, to: now)!,
                merchant: "Cedarwood Property Tax", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
            Transaction(
                id: UUID(), createdAt: now, accountId: UUID(), amount: -89.00,
                date: calendar.date(byAdding: .day, value: -7, to: now)!,
                merchant: "Hudson Coffee Roasters", note: nil, categoryId: nil,
                receiptImagePath: nil, isRecurring: false, recurrenceRule: nil,
                transferPairId: nil, isPending: false
            ),
        ]
        vm.transactions = mockTxns
        vm.allTransactions = mockTxns
        vm.loadedCount = 20
        return vm
    }
}

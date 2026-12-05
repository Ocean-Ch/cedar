import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - Navigation Destinations

enum SidebarDestination: String, CaseIterable, Hashable {
    case dashboard    = "dashboard"
    case accounts     = "accounts"
    case transactions = "transactions"
    case categories   = "categories"
    case budgets      = "budgets"
    case settings     = "settings"

    var label: String {
        switch self {
        case .dashboard:    "Dashboard"
        case .accounts:     "Accounts"
        case .transactions: "Transactions"
        case .categories:   "Categories"
        case .budgets:      "Budgets"
        case .settings:     "Settings"
        }
    }

    var icon: String {
        switch self {
        case .dashboard:    "square.grid.2x2"
        case .accounts:     "building.columns"
        case .transactions: "list.bullet.rectangle"
        case .categories:   "tag"
        case .budgets:      "chart.pie"
        case .settings:     "gear"
        }
    }
}

// MARK: - App Shell

struct ContentView: View {
    @State private var selection: SidebarDestination = .dashboard
    /// Pushed per-account ledger. Lives on the shell so the drill-in sits on
    /// the shell's own NavigationStack — a stack nested inside AccountsView
    /// wasn't torn down reliably (macOS) when the sidebar switched screens
    /// while a detail was pushed, leaving the old screen on top.
    @State private var detailAccount: Account?
    @State private var showNewTransaction = false
    @State private var showNewAccount = false
    @State private var showNewCategory = false
    @State private var showNewBudget = false

    /// Drives a full re-render when the theme changes — the `Color.app*`
    /// tokens read from a static, so views don't auto-observe. Tying
    /// `.id(themeManager.current.id)` to the detail container forces SwiftUI
    /// to rebuild that subtree exactly once per swap.
    private let themeManager: ThemeManager
    @Bindable private var preferences: AppPreferences

    /// Held for launch-time work that isn't owned by a single screen VM
    /// (e.g. refreshing exchange rates).
    private let container: DependencyContainer

    @State private var dashboardViewModel: DashboardViewModel
    @State private var accountsViewModel: AccountsViewModel
    @State private var transactionsViewModel: TransactionsViewModel
    @State private var budgetsViewModel: BudgetsViewModel
    @State private var categoriesViewModel: CategoriesViewModel
    @State private var newTransactionViewModel: NewTransactionViewModel
    @State private var newAccountViewModel: NewAccountViewModel
    @State private var newCategoryViewModel: NewCategoryViewModel
    @State private var newBudgetViewModel: NewBudgetViewModel
    @State private var settingsViewModel: SettingsViewModel

    init(container: DependencyContainer) {
        self.container         = container
        self.themeManager      = container.themeManager
        self.preferences       = container.preferences
        _dashboardViewModel    = State(initialValue: DashboardViewModel(container: container))
        _accountsViewModel     = State(initialValue: AccountsViewModel(container: container))
        _transactionsViewModel = State(initialValue: TransactionsViewModel(container: container))
        _budgetsViewModel      = State(initialValue: BudgetsViewModel(container: container))
        _categoriesViewModel   = State(initialValue: CategoriesViewModel(container: container))
        _newTransactionViewModel = State(initialValue: NewTransactionViewModel(container: container))
        _newAccountViewModel = State(initialValue: NewAccountViewModel(container: container))
        _newCategoryViewModel = State(initialValue: NewCategoryViewModel(container: container))
        _newBudgetViewModel = State(initialValue: NewBudgetViewModel(container: container))
        _settingsViewModel = State(initialValue: SettingsViewModel(container: container))
    }

    var body: some View {
        NavigationSplitView {
            // Every sidebar click pops an open account drill-in before (or
            // instead of) switching screens — including a click on the
            // already-selected section, which a selection binding would no-op.
            SidebarView(selection: selection, onSelect: { destination in
                detailAccount = nil
                selection = destination
            }, bankSync: container.bankSyncCoordinator)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
            .id(themeManager.current.id)
        } detail: {
            NavigationStack {
                detailView(for: selection)
                    // The root screen stays laid out under a pushed account;
                    // its figures mustn't be caught by a drag over the detail.
                    .autoSumHidden(detailAccount != nil)
                    // Account drill-in, pushed on the shell's stack (see
                    // `detailAccount`). Reload on pop so edits/deletes made
                    // inside the detail show in cards and totals right away.
                    .navigationDestination(item: $detailAccount) { account in
                        AccountDetailView(
                            viewModel: accountsViewModel.makeAccountDetailViewModel(for: account)
                        )
                        // A pushed screen's figures don't reach the stack's
                        // own surface, so it hosts drag-to-sum itself.
                        .autoSumSurface(resetWhen: account.id)
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Drag a rectangle over figures to total them (macOS).
            .autoSumSurface(resetWhen: "\(selection)|\(detailAccount?.id.uuidString ?? "")")
            .background(Color.appSurface)
            .id(themeManager.current.id)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    PillButton(
                        label: "New Transaction",
                        style: .primary,
                        action: { showNewTransaction = true }
                    )
                }
            }
            #if os(macOS)
            .toolbarBackground(Color.appSurface, for: .windowToolbar)
            #endif
        }
        .navigationSplitViewStyle(.balanced)
        #if os(macOS)
        // The window's floor: every screen keeps ~700pt beside the sidebar,
        // enough for its controls to re-flow (`ViewThatFits`) rather than
        // squeeze. Below it nothing reads well, so the window stops there.
        .frame(minWidth: 920, minHeight: 700)
        #endif
        .onChange(of: detailAccount) { _, account in
            if account == nil { accountsViewModel.load() }
        }
        // Single grain overlay spans both panes — Arc-style. The overlay is
        // pure render, no hit-testing, so toolbars and controls underneath
        // remain interactive.
        .grainOverlay(preferences.grainIntensity)
        // Propagate the active palette's light/dark intent to OS chrome
        // (title bar, native menus, alert backgrounds). Custom surface
        // tokens stay in control of the body; this only affects what
        // SwiftUI / AppKit render on our behalf.
        .preferredColorScheme(themeManager.current.colorScheme)
        #if os(macOS)
        // Removes the default hairline between title bar and content (reads as a “shadow”
        // above controls that sit on the split of toolbar vs. content).
        .background { TitlebarSeparatorStyleNone() }
        #endif
        .sheet(isPresented: $showNewTransaction, onDismiss: {
            guard newTransactionViewModel.didSave else { return }
            dashboardViewModel.load()
            transactionsViewModel.load()
            accountsViewModel.load()
            budgetsViewModel.load()
            categoriesViewModel.load()
            newTransactionViewModel.reset()
        }) {
            NewTransactionView(viewModel: newTransactionViewModel)
                // Keep the modal aligned with the design reference instead of
                // collapsing to a fitted width on macOS.
                .transactionSheetFrame()
        }
        .sheet(isPresented: $showNewAccount, onDismiss: {
            guard newAccountViewModel.didSave else { return }
            accountsViewModel.load()
            dashboardViewModel.load()
            newAccountViewModel.reset()
        }) {
            NewAccountView(viewModel: newAccountViewModel)
        }
        .sheet(isPresented: $showNewCategory, onDismiss: {
            guard newCategoryViewModel.didSave else { return }
            categoriesViewModel.load()
            budgetsViewModel.load()
            newCategoryViewModel.reset()
        }) {
            NewCategoryView(viewModel: newCategoryViewModel)
        }
        .sheet(isPresented: $showNewBudget, onDismiss: {
            guard newBudgetViewModel.didSave else { return }
            budgetsViewModel.load()
            dashboardViewModel.load()
            newBudgetViewModel.reset()
        }) {
            NewBudgetView(viewModel: newBudgetViewModel)
        }
        // Kick off Plaid sync on launch if any connections exist. Throttled
        // inside autoSyncIfDue, so a quick quit-and-relaunch won't re-hit Plaid.
        // Errors surface on per-connection rows in Settings — fire and forget.
        .task {
            container.cloudSync.resumeIfEnabled()
        }
        // Rows arrived from another device through sync: reload what's on
        // screen, and the bank list (a connection may have come with them).
        .onChange(of: container.cloudSync.appliedGeneration) { _, _ in
            dashboardViewModel.load()
            accountsViewModel.load()
            transactionsViewModel.load()
            budgetsViewModel.load()
            categoriesViewModel.load()
            settingsViewModel.bankSync.refreshConnections()
        }
        .task {
            settingsViewModel.bankSync.autoSyncIfDue()
        }
        // Re-sync when the app returns to the foreground so balances and
        // transactions stay current without the user reaching for "Sync Now".
        // autoSyncIfDue's throttle means focus-flipping never hammers Plaid.
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            settingsViewModel.bankSync.autoSyncIfDue()
            container.cloudSync.syncIfEnabled()
        }
        #endif
        // Refresh FX rates once per launch, then reload the money-facing
        // screens so converted aggregates reflect today's rates. Fire-and-
        // forget: on failure the cached snapshot (loaded at init) still drives
        // conversion, so this never blocks or errors in the user's face.
        .task {
            do {
                try await container.refreshExchangeRates.execute()
                // Reload the money-facing screens so converted aggregates
                // reflect today's rates.
                dashboardViewModel.load()
                accountsViewModel.load()
                transactionsViewModel.load()
            } catch {
                // Cached rates (loaded at init) still drive conversion — a
                // failed refresh is a silent no-op, not a user-facing error.
            }
        }
    }

    @ViewBuilder
    private func detailView(for destination: SidebarDestination) -> some View {
        switch destination {
        case .dashboard:
            DashboardView(
                viewModel: dashboardViewModel,
                sync: container.cloudSync,
                onNavigateToBudgets: { selection = .budgets },
                onNavigateToReview: {
                    // Arm the filter before switching so the Transactions
                    // screen appears already scoped to the review queue.
                    transactionsViewModel.activateReviewFilter()
                    selection = .transactions
                }
            )
        case .accounts:
            AccountsView(
                viewModel: accountsViewModel,
                onAddAccount: { showNewAccount = true },
                onOpenAccount: { detailAccount = $0 }
            )
        case .transactions:
            TransactionsView(viewModel: transactionsViewModel)
        case .budgets:
            BudgetsView(
                viewModel: budgetsViewModel,
                onAddBudget: { showNewBudget = true }
            )
        case .categories:
            CategoriesView(viewModel: categoriesViewModel, onAddCategory: { showNewCategory = true })
        case .settings:
            SettingsView(viewModel: settingsViewModel)
        }
    }
}

// MARK: - Preview

#Preview {
    let db = try! AppDatabase.makeInMemory()
    let container = DependencyContainer(db: db)
    ContentView(container: container)
        .frame(width: 1100, height: 700)
}

// MARK: - macOS window chrome

#if os(macOS)
/// Disables the system title bar / content separator so it does not sit visually on top of
/// toolbar controls.
private struct TitlebarSeparatorStyleNone: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.frame = .zero
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            nsView.window?.titlebarSeparatorStyle = .none
        }
    }
}
#endif

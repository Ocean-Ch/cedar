#if os(iOS)
import SwiftUI

// MARK: - iPhoneRootView
// The iPhone app shell. Where macOS uses a NavigationSplitView sidebar
// (`ContentView`), iPhone uses the platform-idiomatic tab bar. Everything
// below the UI — DependencyContainer, use cases, GRDB — is shared verbatim;
// only the shell and the per-screen layout differ.
//
// Five tabs, one per money-facing screen: Dashboard · Accounts · Activity ·
// Budgets · Categories. Categories is a core screen (it's where the user
// answers "where does my money go?"), so it earns a tab rather than a spot
// under "More". Settings is reached from a gear on the Dashboard — the
// same place Apple's own Fitness and Health apps keep their profile entry.
//
// Each tab's navigation-bar "+" creates that tab's own thing (a transaction
// on Dashboard and Activity, an account on Accounts, a budget on Budgets, a
// category on Categories) — the iOS convention, and the phone's version of
// the product rule "one primary action per screen, in one place".

struct iPhoneRootView: View {
    private let container: DependencyContainer
    private let themeManager: ThemeManager
    @Bindable private var preferences: AppPreferences

    @State private var selection: AppTab = .dashboard

    // Screen view models — owned here so each tab binds to a live instance,
    // mirroring how `ContentView` owns them on macOS.
    @State private var dashboardViewModel: DashboardViewModel
    @State private var accountsViewModel: AccountsViewModel
    @State private var transactionsViewModel: TransactionsViewModel
    @State private var budgetsViewModel: BudgetsViewModel
    @State private var categoriesViewModel: CategoriesViewModel
    @State private var settingsViewModel: SettingsViewModel
    @State private var newTransactionViewModel: NewTransactionViewModel
    @State private var newAccountViewModel: NewAccountViewModel
    @State private var newCategoryViewModel: NewCategoryViewModel
    @State private var newBudgetViewModel: NewBudgetViewModel

    @State private var showNewTransaction = false
    @State private var showNewAccount = false
    @State private var showNewCategory = false
    @State private var showNewBudget = false
    @State private var showSettings = false

    // Named AppTab (not Tab) so it can't shadow SwiftUI's `Tab` inside `body`.
    enum AppTab: Hashable {
        case dashboard, accounts, transactions, budgets, categories
    }

    init(container: DependencyContainer) {
        self.container    = container
        self.themeManager = container.themeManager
        self.preferences  = container.preferences
        _dashboardViewModel      = State(initialValue: DashboardViewModel(container: container))
        _accountsViewModel       = State(initialValue: AccountsViewModel(container: container))
        _transactionsViewModel   = State(initialValue: TransactionsViewModel(container: container))
        _budgetsViewModel        = State(initialValue: BudgetsViewModel(container: container))
        _categoriesViewModel     = State(initialValue: CategoriesViewModel(container: container))
        _settingsViewModel       = State(initialValue: SettingsViewModel(container: container))
        _newTransactionViewModel = State(initialValue: NewTransactionViewModel(container: container))
        _newAccountViewModel     = State(initialValue: NewAccountViewModel(container: container))
        _newCategoryViewModel    = State(initialValue: NewCategoryViewModel(container: container))
        _newBudgetViewModel      = State(initialValue: NewBudgetViewModel(container: container))
        // Bars must be styled before the first navigation/tab bar is created.
        iPhoneChrome.apply()
        #if DEBUG
        switch iPhoneDebugRoute.tab {
        case "accounts":   _selection = State(initialValue: .accounts)
        case "activity":   _selection = State(initialValue: .transactions)
        case "budgets":    _selection = State(initialValue: .budgets)
        case "categories": _selection = State(initialValue: .categories)
        default: break
        }
        #endif
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Dashboard", systemImage: "square.grid.2x2", value: AppTab.dashboard) {
                dashboardTab
            }
            Tab("Accounts", systemImage: "building.columns", value: AppTab.accounts) {
                accountsTab
            }
            Tab("Activity", systemImage: "list.bullet.rectangle", value: AppTab.transactions) {
                transactionsTab
            }
            Tab("Budgets", systemImage: "chart.pie", value: AppTab.budgets) {
                budgetsTab
            }
            Tab("Categories", systemImage: "tag", value: AppTab.categories) {
                categoriesTab
            }
        }
        .tint(Color.appPrimary)
        // `Color.app*` tokens read from a static, so a theme swap needs one
        // rebuild of the shell — and the system bars, whose appearance
        // proxies only apply to bars created after `iPhoneChrome.apply()`.
        .id(themeManager.current.id)
        .onChange(of: themeManager.current.id) { _, _ in iPhoneChrome.apply() }
        .preferredColorScheme(themeManager.current.colorScheme)
        // Same atmospheric grain as macOS, spanning the whole shell.
        .grainOverlay(preferences.grainIntensity)
        .sheet(isPresented: $showNewTransaction, onDismiss: reloadAfterTransaction) {
            NewTransactionView(viewModel: newTransactionViewModel)
        }
        .sheet(isPresented: $showNewAccount, onDismiss: reloadAfterAccount) {
            NewAccountView(viewModel: newAccountViewModel)
        }
        .sheet(isPresented: $showNewCategory, onDismiss: reloadAfterCategory) {
            NewCategoryView(viewModel: newCategoryViewModel)
        }
        .sheet(isPresented: $showNewBudget, onDismiss: reloadAfterBudget) {
            NewBudgetView(viewModel: newBudgetViewModel)
        }
        // Launch-time work, identical to the macOS shell: sync banks if due
        // (again whenever the app returns to the foreground) and refresh FX
        // rates, then reload the money-facing screens.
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
        .onReceive(NotificationCenter.default.publisher(for: Platform.didBecomeActiveNotification)) { _ in
            settingsViewModel.bankSync.autoSyncIfDue()
            container.cloudSync.syncIfEnabled()
        }
        .task {
            do {
                try await container.refreshExchangeRates.execute()
                dashboardViewModel.load()
                accountsViewModel.load()
                transactionsViewModel.load()
            } catch {
                // Cached rates still drive conversion — a failed refresh is a
                // silent no-op, not a user-facing error.
            }
        }
    }

    // MARK: - Tabs

    private var dashboardTab: some View {
        NavigationStack {
            iPhoneDashboardView(
                viewModel: dashboardViewModel,
                sync: container.cloudSync,
                onOpenSettings: { showSettings = true },
                onNewTransaction: { showNewTransaction = true },
                onNavigateToBudgets: { selection = .budgets },
                onNavigateToActivity: { selection = .transactions },
                onNavigateToReview: {
                    // Arm the filter before switching so the Activity screen
                    // appears already scoped to the review queue.
                    transactionsViewModel.activateReviewFilter()
                    selection = .transactions
                }
            )
            .navigationDestination(isPresented: $showSettings) {
                iPhoneSettingsView(viewModel: settingsViewModel)
            }
            #if DEBUG
            .onAppear {
                switch iPhoneDebugRoute.route {
                case "settings": showSettings = true
                case "new":      showNewTransaction = true
                default: break
                }
            }
            #endif
        }
    }

    private var accountsTab: some View {
        iPhoneAccountsView(
            viewModel: accountsViewModel,
            onAddAccount: { showNewAccount = true }
        )
    }

    private var transactionsTab: some View {
        NavigationStack {
            iPhoneTransactionsView(
                viewModel: transactionsViewModel,
                onNewTransaction: { showNewTransaction = true }
            )
        }
    }

    private var budgetsTab: some View {
        NavigationStack {
            iPhoneBudgetsView(
                viewModel: budgetsViewModel,
                onAddBudget: { showNewBudget = true }
            )
        }
    }

    private var categoriesTab: some View {
        iPhoneCategoriesView(
            viewModel: categoriesViewModel,
            onAddCategory: { showNewCategory = true }
        )
    }

    // MARK: - Post-save reloads (mirror ContentView's onDismiss guards)

    private func reloadAfterTransaction() {
        guard newTransactionViewModel.didSave else { return }
        dashboardViewModel.load()
        transactionsViewModel.load()
        accountsViewModel.load()
        budgetsViewModel.load()
        categoriesViewModel.load()
        newTransactionViewModel.reset()
    }

    private func reloadAfterAccount() {
        guard newAccountViewModel.didSave else { return }
        accountsViewModel.load()
        dashboardViewModel.load()
        newAccountViewModel.reset()
    }

    private func reloadAfterCategory() {
        guard newCategoryViewModel.didSave else { return }
        categoriesViewModel.load()
        budgetsViewModel.load()
        newCategoryViewModel.reset()
    }

    private func reloadAfterBudget() {
        guard newBudgetViewModel.didSave else { return }
        budgetsViewModel.load()
        dashboardViewModel.load()
        newBudgetViewModel.reset()
    }
}
#endif

#if os(iOS)
import SwiftUI

// MARK: - iPhoneRootView
// The iPhone app shell. Where macOS uses a NavigationSplitView sidebar
// (`ContentView`), iPhone uses the platform-idiomatic tab bar. Everything below
// the UI — DependencyContainer, use cases, GRDB — is shared verbatim; only the
// shell and the per-screen layout differ.
//
// Cedar has six destinations; a tab bar seats about five comfortably (Apple's
// guidance), so the four everyday money-facing screens get tabs and Categories
// + Settings live one level in under "More". This keeps the bar calm rather
// than cramming six items or spilling into a system "More" list.
//
// The New Transaction global CTA — a toolbar pill on every macOS screen —
// becomes a nav-bar "+" on the money-facing tabs, presenting the same
// `NewTransactionView` as a full-height sheet.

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

    // Named AppTab (not Tab) so it can't shadow SwiftUI's `Tab` inside `body`.
    enum AppTab: Hashable {
        case dashboard, accounts, transactions, budgets, more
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

            Tab("More", systemImage: "ellipsis", value: AppTab.more) {
                moreTab
            }
        }
        .tint(Color.appPrimary)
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
        // Launch-time work, identical to the macOS shell: kick a bank sync and
        // refresh FX rates, then reload the money-facing screens.
        .task {
            settingsViewModel.bankSync.syncAllOnLaunch()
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
            DashboardView(
                viewModel: dashboardViewModel,
                onNavigateToBudgets: { selection = .budgets }
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { newTransactionToolbarItem }
        }
    }

    private var accountsTab: some View {
        NavigationStack {
            AccountsView(
                viewModel: accountsViewModel,
                onAddAccount: { showNewAccount = true }
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { newTransactionToolbarItem }
        }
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
            BudgetsView(
                viewModel: budgetsViewModel,
                onAddBudget: { showNewBudget = true }
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { newTransactionToolbarItem }
        }
    }

    // Categories + Settings tuck in here so the tab bar stays at five items.
    private var moreTab: some View {
        NavigationStack {
            List {
                NavigationLink {
                    CategoriesView(
                        viewModel: categoriesViewModel,
                        onAddCategory: { showNewCategory = true }
                    )
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("Categories", systemImage: "tag")
                }

                NavigationLink {
                    SettingsView(viewModel: settingsViewModel)
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("Settings", systemImage: "gear")
                }
            }
            .navigationTitle("More")
            .scrollContentBackground(.hidden)
            .background(Color.appSurface)
        }
    }

    // MARK: - Shared toolbar

    private var newTransactionToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            // Title + symbol: the toolbar renders the icon, VoiceOver the title.
            Button("New Transaction", systemImage: "plus") {
                showNewTransaction = true
            }
        }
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

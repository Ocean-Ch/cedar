import Foundation

/// Wires concrete repositories into use cases. The only place in the app where concrete types are instantiated.
class DependencyContainer {
    let db: AppDatabase

    // MARK: - Settings-owned state

    /// User-facing preferences (display currency, week-start, default budget
    /// period). One shared instance so VMs across screens read consistent
    /// values; persistence handled inside AppPreferences.
    lazy var preferences: AppPreferences = AppPreferences()

    /// Owns the active visual theme. Initialised after AppPreferences so the
    /// persisted theme ID seeds `Theme.current` before any view appears.
    lazy var themeManager: ThemeManager = ThemeManager()

    // MARK: - Repositories

    lazy var accountRepo: AccountRepositoryProtocol = GRDBAccountRepository(db: db)
    lazy var transactionRepo: TransactionRepositoryProtocol = GRDBTransactionRepository(db: db)
    lazy var categoryRepo: CategoryRepositoryProtocol = GRDBCategoryRepository(db: db)
    lazy var tagRepo: TagRepositoryProtocol = GRDBTagRepository(db: db)
    lazy var budgetRepo: BudgetRepositoryProtocol = GRDBBudgetRepository(db: db)
    lazy var ruleRepo: RuleRepositoryProtocol = GRDBRuleRepository(db: db)
    lazy var assetRepo: AssetRepositoryProtocol = GRDBAssetRepository(db: db)
    lazy var liabilityRepo: LiabilityRepositoryProtocol = GRDBLiabilityRepository(db: db)
    lazy var plaidConnectionRepo: PlaidConnectionRepositoryProtocol = GRDBPlaidConnectionRepository(db: db)
    lazy var plaidAccountLinkRepo: PlaidAccountLinkRepositoryProtocol = GRDBPlaidAccountLinkRepository(db: db)
    lazy var exchangeRateRepo: ExchangeRateRepositoryProtocol = GRDBExchangeRateRepository(db: db)
    lazy var accountValueSnapshotRepo: AccountValueSnapshotRepositoryProtocol = GRDBAccountValueSnapshotRepository(db: db)
    lazy var investmentHoldingRepo: InvestmentHoldingRepositoryProtocol = GRDBInvestmentHoldingRepository(db: db)
    lazy var parkedPlaidTransactionRepo: ParkedPlaidTransactionRepositoryProtocol = GRDBParkedPlaidTransactionRepository(db: db)
    lazy var syncStore: SyncStoreProtocol = GRDBSyncStore(db: db)

    // MARK: - Plaid services
    lazy var plaidKeychain: PlaidKeychainService = PlaidKeychainService()
    lazy var plaidAPIClient: PlaidAPIClient = PlaidAPIClient(keychain: plaidKeychain)
    @MainActor lazy var plaidSyncEngine: PlaidSyncEngine = PlaidSyncEngine(
        api: plaidAPIClient,
        keychain: plaidKeychain,
        connections: plaidConnectionRepo,
        links: plaidAccountLinkRepo,
        accounts: accountRepo,
        transactions: transactionRepo,
        rules: ruleRepo,
        tags: tagRepo,
        categories: categoryRepo,
        valueSnapshots: accountValueSnapshotRepo,
        holdings: investmentHoldingRepo,
        parked: parkedPlaidTransactionRepo
    )

    /// Shared across Settings (full management UI) and Accounts (one-tap
    /// sync from the holdings screen). Lazy so it only spins up when
    /// either screen actually loads, but reused thereafter so the two
    /// screens observe the same sync state.
    @MainActor lazy var bankSyncCoordinator: BankSyncCoordinator = BankSyncCoordinator(container: self)

    /// Ledger sync between devices (docs/sync.md). Shared by both shells
    /// and Settings.
    @MainActor lazy var cloudSync: CloudSyncCoordinator = CloudSyncCoordinator(
        store: syncStore,
        ledger: PlaidEnvironment.current.syncLedgerName,
        // Bank tokens in the iCloud Keychain with an empty ledger here: Cedar
        // is set up on another device.
        otherDeviceSignal: { [plaidKeychain] in plaidKeychain.hasSyncedAccessTokens() }
    )

    #if DEBUG
    // MARK: - Debug introspection (read-only, loopback, DEBUG-only)
    // Powers an HTTP API for automated screen-data verification. Compiled out
    // of Release; only listens when CEDAR_DEBUG_API is set (Cedar-Sandbox).
    lazy var debugQueryService = DebugQueryService(db: db)
    lazy var debugServer = DebugServer(container: self)
    #endif

    // MARK: - Account Use Cases

    lazy var createAccount = CreateAccountUseCase(accounts: accountRepo)
    lazy var updateAccount = UpdateAccountUseCase(accounts: accountRepo)
    lazy var deleteAccount = DeleteAccountUseCase(accounts: accountRepo, transactions: transactionRepo)
    lazy var getAccounts = GetAccountsUseCase(accounts: accountRepo)
    lazy var getAccountBalance = GetAccountBalanceUseCase(accounts: accountRepo, transactions: transactionRepo, valueSnapshots: accountValueSnapshotRepo)

    // MARK: - Transaction Use Cases

    lazy var createTransaction = CreateTransactionUseCase(transactions: transactionRepo, accounts: accountRepo, tags: tagRepo)
    lazy var updateTransaction = UpdateTransactionUseCase(transactions: transactionRepo, accounts: accountRepo, tags: tagRepo)
    lazy var deleteTransaction = DeleteTransactionUseCase(transactions: transactionRepo)
    lazy var getTransaction = GetTransactionUseCase(transactions: transactionRepo)
    lazy var getTransactions = GetTransactionsUseCase(transactions: transactionRepo)
    lazy var suggestCategories = SuggestCategoriesUseCase(transactions: transactionRepo, categories: categoryRepo, rules: ruleRepo, tags: tagRepo, accounts: accountRepo)
    lazy var markSeen = MarkSeenUseCase(transactions: transactionRepo)
    lazy var createTransfer = CreateTransferUseCase(transactions: transactionRepo)
    lazy var markTransfer = MarkTransferUseCase(transactions: transactionRepo)
    lazy var unmarkTransfer = UnmarkTransferUseCase(transactions: transactionRepo)
    lazy var markTransferToAccount = MarkTransferToAccountUseCase(transactions: transactionRepo, accounts: accountRepo, valueSnapshots: accountValueSnapshotRepo)
    lazy var importTransactions = ImportTransactionsUseCase(transactions: transactionRepo, rules: ruleRepo, tags: tagRepo, categories: categoryRepo)
    lazy var exportTransactions = ExportTransactionsUseCase(transactions: transactionRepo)
    lazy var findDuplicateImports = FindDuplicateImportsUseCase(transactions: transactionRepo, accounts: accountRepo)
    lazy var removeDuplicateImports = RemoveDuplicateImportsUseCase(transactions: transactionRepo)

    // MARK: - Category Use Cases

    lazy var createCategory = CreateCategoryUseCase(categories: categoryRepo)
    lazy var updateCategory = UpdateCategoryUseCase(categories: categoryRepo)
    lazy var deleteCategory = DeleteCategoryUseCase(categories: categoryRepo, transactions: transactionRepo, rules: ruleRepo)
    lazy var getCategories = GetCategoriesUseCase(categories: categoryRepo)
    lazy var restoreSystemCategories = RestoreSystemCategoriesUseCase(categories: categoryRepo)

    // MARK: - Tag Use Cases

    lazy var createTag = CreateTagUseCase(tags: tagRepo)
    lazy var updateTag = UpdateTagUseCase(tags: tagRepo)
    lazy var deleteTag = DeleteTagUseCase(tags: tagRepo, transactions: transactionRepo)
    lazy var getTags = GetTagsUseCase(tags: tagRepo)

    // MARK: - Budget Use Cases

    lazy var createBudget = CreateBudgetUseCase(budgets: budgetRepo)
    lazy var updateBudget = UpdateBudgetUseCase(budgets: budgetRepo)
    lazy var deleteBudget = DeleteBudgetUseCase(budgets: budgetRepo)
    lazy var getBudgetSummary = GetBudgetSummaryUseCase(budgets: budgetRepo, transactions: transactionRepo, accounts: accountRepo)
    lazy var getAllBudgetSummaries = GetAllBudgetSummariesUseCase(budgets: budgetRepo, transactions: transactionRepo, accounts: accountRepo)

    // MARK: - Rule Use Cases

    lazy var createRule = CreateRuleUseCase(rules: ruleRepo)
    lazy var applyTransferRules = ApplyTransferRulesUseCase(transactions: transactionRepo, accounts: accountRepo, rules: ruleRepo, valueSnapshots: accountValueSnapshotRepo)
    lazy var updateRule = UpdateRuleUseCase(rules: ruleRepo)
    lazy var deleteRule = DeleteRuleUseCase(rules: ruleRepo)
    lazy var getRules = GetRulesUseCase(rules: ruleRepo)
    lazy var reorderRules = ReorderRulesUseCase(rules: ruleRepo)

    // MARK: - Asset Use Cases

    lazy var createAsset = CreateAssetUseCase(assets: assetRepo)
    lazy var updateAsset = UpdateAssetUseCase(assets: assetRepo)
    lazy var deleteAsset = DeleteAssetUseCase(assets: assetRepo)
    lazy var getAssets = GetAssetsUseCase(assets: assetRepo)
    lazy var updateAssetValuation = UpdateAssetValuationUseCase(assets: assetRepo)

    // MARK: - Liability Use Cases

    lazy var createLiability = CreateLiabilityUseCase(liabilities: liabilityRepo)
    lazy var updateLiability = UpdateLiabilityUseCase(liabilities: liabilityRepo)
    lazy var deleteLiability = DeleteLiabilityUseCase(liabilities: liabilityRepo)
    lazy var getLiabilities = GetLiabilitiesUseCase(liabilities: liabilityRepo)

    // MARK: - Plaid Use Cases

    lazy var getPlaidConnections = GetPlaidConnectionsUseCase(connections: plaidConnectionRepo)
    lazy var createPlaidConnection = CreatePlaidConnectionUseCase(connections: plaidConnectionRepo)
    lazy var deletePlaidConnection = DeletePlaidConnectionUseCase(
        connections: plaidConnectionRepo,
        links: plaidAccountLinkRepo,
        keychain: plaidKeychain
    )
    lazy var savePlaidAccountMapping = SavePlaidAccountMappingUseCase(
        accounts: accountRepo,
        links: plaidAccountLinkRepo
    )
    lazy var unlinkPlaidAccount = UnlinkPlaidAccountUseCase(links: plaidAccountLinkRepo)
    lazy var resetPlaidConnectionCursor = ResetPlaidConnectionCursorUseCase(
        connections: plaidConnectionRepo
    )

    // MARK: - Report Use Cases

    lazy var getNetWorth = GetNetWorthUseCase(accounts: accountRepo, transactions: transactionRepo, assets: assetRepo, liabilities: liabilityRepo, valueSnapshots: accountValueSnapshotRepo)
    lazy var getAccountValueHistory = GetAccountValueHistoryUseCase(valueSnapshots: accountValueSnapshotRepo)
    lazy var getAccountHoldings = GetAccountHoldingsUseCase(holdings: investmentHoldingRepo)
    lazy var getSpendingByCategory = GetSpendingByCategoryUseCase(transactions: transactionRepo, categories: categoryRepo, accounts: accountRepo)

    // MARK: - Exchange rates (multi-currency)

    lazy var exchangeRateProvider: ExchangeRateProvider = FrankfurterExchangeRateProvider()
    lazy var refreshExchangeRates = RefreshExchangeRatesUseCase(
        provider: exchangeRateProvider,
        repo: exchangeRateRepo
    )
    lazy var getSpendingOverTime = GetSpendingOverTimeUseCase(transactions: transactionRepo)
    lazy var getBudgetVsActual = GetBudgetVsActualUseCase(budgets: budgetRepo, transactions: transactionRepo, categories: categoryRepo, accounts: accountRepo)

    init(db: AppDatabase) {
        self.db = db
        // Seed the shared currency converter from the last cached snapshot so
        // the very first render already converts. A network refresh runs on
        // launch (see ContentView) to bring it up to date.
        refreshExchangeRates.loadFromCache()
    }
}

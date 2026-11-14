import Foundation

/// Computes the user's net worth from accounts, assets, and liabilities.
///
/// Account values are *live* balances (see `AccountBalanceCalculator`) —
/// opening balance plus every posted transaction for ledger accounts, the
/// latest market value for brokerages linked through Plaid Investments. Net
/// worth therefore moves in step with the ledger and the market without
/// needing any materialized account totals.
struct GetNetWorthUseCase {

    struct NetWorthLineItem {
        enum ItemType { case account, asset, liability }
        var name: String
        var value: Decimal
        var type: ItemType
    }

    struct Output {
        var accountsTotal: Decimal
        var assetsTotal: Decimal
        var liabilitiesTotal: Decimal
        var netWorth: Decimal
        var breakdown: [NetWorthLineItem]
        /// Net worth composed per currency (each account in its own currency;
        /// assets − liabilities in the display currency, since those carry no
        /// currency of their own). Drives the per-currency inline breakdown;
        /// `netWorth` remains the convert-mode single figure.
        var netWorthBreakdown: MoneyBreakdown
    }

    private let accounts: AccountRepositoryProtocol
    private let transactions: TransactionRepositoryProtocol
    private let assets: AssetRepositoryProtocol
    private let liabilities: LiabilityRepositoryProtocol
    private let valueSnapshots: AccountValueSnapshotRepositoryProtocol

    init(
        accounts: AccountRepositoryProtocol,
        transactions: TransactionRepositoryProtocol,
        assets: AssetRepositoryProtocol,
        liabilities: LiabilityRepositoryProtocol,
        valueSnapshots: AccountValueSnapshotRepositoryProtocol
    ) {
        self.accounts = accounts
        self.transactions = transactions
        self.assets = assets
        self.liabilities = liabilities
        self.valueSnapshots = valueSnapshots
    }

    func execute() throws -> Output {
        let allAccounts = try accounts.fetchAll()
        let allAssets = try assets.fetchAll()
        let allLiabilities = try liabilities.fetchAll()

        let balancesById = AccountBalanceCalculator.balances(
            accounts: allAccounts,
            transactions: try transactions.fetchAll(filter: TransactionFilter()),
            valueSnapshots: try valueSnapshots.fetchAll()
        )
        let liveBalances: [(account: Account, balance: Decimal)] = allAccounts.map { account in
            (account, balancesById[account.id] ?? account.openingBalance)
        }

        // Convert every account balance into the user's display currency so a
        // CAD account and a USD account sum to one meaningful total. Assets and
        // liabilities carry no currency of their own (they're entered in the
        // display currency), so they pass through unconverted.
        let display = AppPreferences.displayCurrencyCode
        let converter = CurrencyConverter.shared
        func inDisplay(_ balance: Decimal, _ account: Account) -> Decimal {
            converter.convert(balance, from: account.currency, to: display)
        }

        let accountsTotal = liveBalances.reduce(Decimal.zero) { $0 + inDisplay($1.balance, $1.account) }
        let assetsTotal = allAssets.reduce(Decimal.zero) { $0 + $1.currentValue }
        let liabilitiesTotal = allLiabilities.reduce(Decimal.zero) { $0 + $1.currentBalance }
        let netWorth = accountsTotal + assetsTotal - liabilitiesTotal

        var breakdown: [NetWorthLineItem] = []
        breakdown += liveBalances.map { NetWorthLineItem(name: $0.account.name, value: inDisplay($0.balance, $0.account), type: .account) }
        breakdown += allAssets.map { NetWorthLineItem(name: $0.name, value: $0.currentValue, type: .asset) }
        breakdown += allLiabilities.map { NetWorthLineItem(name: $0.name, value: -$0.currentBalance, type: .liability) }

        // Per-currency composition: each account contributes in its own
        // currency; assets and liabilities net into the display currency.
        var netWorthBreakdown = MoneyBreakdown()
        for line in liveBalances { netWorthBreakdown.add(line.balance, line.account.currency) }
        netWorthBreakdown.add(assetsTotal - liabilitiesTotal, display)

        return Output(
            accountsTotal: accountsTotal,
            assetsTotal: assetsTotal,
            liabilitiesTotal: liabilitiesTotal,
            netWorth: netWorth,
            breakdown: breakdown,
            netWorthBreakdown: netWorthBreakdown
        )
    }
}

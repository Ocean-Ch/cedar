import Foundation

/// Computes the user's net worth from accounts, assets, and liabilities.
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
    }

    private let accounts: AccountRepositoryProtocol
    private let assets: AssetRepositoryProtocol
    private let liabilities: LiabilityRepositoryProtocol

    init(
        accounts: AccountRepositoryProtocol,
        assets: AssetRepositoryProtocol,
        liabilities: LiabilityRepositoryProtocol
    ) {
        self.accounts = accounts
        self.assets = assets
        self.liabilities = liabilities
    }

    func execute() throws -> Output {
        let allAccounts = try accounts.fetchAll()
        let allAssets = try assets.fetchAll()
        let allLiabilities = try liabilities.fetchAll()

        let accountsTotal = allAccounts.reduce(Decimal.zero) { $0 + $1.balance }
        let assetsTotal = allAssets.reduce(Decimal.zero) { $0 + $1.currentValue }
        let liabilitiesTotal = allLiabilities.reduce(Decimal.zero) { $0 + $1.currentBalance }
        let netWorth = accountsTotal + assetsTotal - liabilitiesTotal

        var breakdown: [NetWorthLineItem] = []
        breakdown += allAccounts.map { NetWorthLineItem(name: $0.name, value: $0.balance, type: .account) }
        breakdown += allAssets.map { NetWorthLineItem(name: $0.name, value: $0.currentValue, type: .asset) }
        breakdown += allLiabilities.map { NetWorthLineItem(name: $0.name, value: -$0.currentBalance, type: .liability) }

        return Output(
            accountsTotal: accountsTotal,
            assetsTotal: assetsTotal,
            liabilitiesTotal: liabilitiesTotal,
            netWorth: netWorth,
            breakdown: breakdown
        )
    }
}

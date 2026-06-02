import Foundation

/// Materializes the user's choices from the post-Link "Map Your Accounts"
/// sheet (Flow B). For each Plaid account the user either picks an
/// existing Cedar account or asks for a new one to be created; in both
/// cases a `plaid_account_link` row is written.
struct SavePlaidAccountMappingUseCase {

    /// One row in the mapping sheet — already resolved into either
    /// `.existing(UUID)` or `.create(...)` so this use case never has to
    /// branch on UI state. New accounts carry the Plaid-reported current
    /// balance so the Account screen reads the same number the user saw
    /// on the mapping card the instant the sheet dismisses (before sync
    /// pulls history).
    enum CedarTarget: Equatable {
        case existing(UUID)
        case create(name: String, type: AccountType, currency: String, openingBalance: Decimal)
    }

    struct Item: Equatable {
        var plaidAccountId: String
        var plaidAccountName: String
        var plaidAccountType: String
        var plaidAccountSubtype: String
        var target: CedarTarget
    }

    struct Input {
        var connectionId: UUID
        var items: [Item]
    }

    struct Output {
        var savedLinks: [PlaidAccountLink]
        var createdAccounts: [Account]
    }

    private let accounts: AccountRepositoryProtocol
    private let links: PlaidAccountLinkRepositoryProtocol

    init(
        accounts: AccountRepositoryProtocol,
        links: PlaidAccountLinkRepositoryProtocol
    ) {
        self.accounts = accounts
        self.links = links
    }

    func execute(_ input: Input) throws -> Output {
        guard !input.items.isEmpty else {
            throw AppError.validationFailed("At least one account must be mapped")
        }

        var savedLinks: [PlaidAccountLink] = []
        var createdAccounts: [Account] = []

        for item in input.items {
            let cedarAccountId: UUID
            switch item.target {
            case .existing(let id):
                cedarAccountId = id
            case .create(let name, let type, let currency, let openingBalance):
                guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                    throw AppError.validationFailed("New account name cannot be empty")
                }
                let account = Account(
                    id: UUID(),
                    createdAt: Date(),
                    name: name,
                    type: type,
                    currency: currency.uppercased(),
                    openingBalance: openingBalance
                )
                try accounts.save(account)
                createdAccounts.append(account)
                cedarAccountId = account.id
            }

            let link = PlaidAccountLink(
                id: UUID(),
                createdAt: Date(),
                plaidAccountId: item.plaidAccountId,
                plaidConnectionId: input.connectionId,
                cedarAccountId: cedarAccountId,
                plaidAccountName: item.plaidAccountName,
                plaidAccountType: item.plaidAccountType,
                plaidAccountSubtype: item.plaidAccountSubtype
            )
            try links.save(link)
            savedLinks.append(link)
        }

        return Output(savedLinks: savedLinks, createdAccounts: createdAccounts)
    }
}

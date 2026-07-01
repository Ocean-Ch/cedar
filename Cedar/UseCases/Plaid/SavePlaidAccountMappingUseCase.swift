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
        /// The connection's institution (e.g. "Chase"). Used to disambiguate a
        /// new account whose name collides with one that already exists.
        var institutionName: String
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

        // Names already taken — existing accounts plus any created earlier in
        // this same batch — so a newly created account never collides. On a
        // clash we disambiguate with the institution, e.g. "Checking (Chase)".
        var usedNames = Set(try accounts.fetchAll().map { Self.normalize($0.name) })

        for item in input.items {
            let cedarAccountId: UUID
            switch item.target {
            case .existing(let id):
                cedarAccountId = id
            case .create(let name, let type, let currency, let openingBalance):
                guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                    throw AppError.validationFailed("New account name cannot be empty")
                }
                let resolvedName = Self.disambiguate(
                    name: name,
                    institution: input.institutionName,
                    against: &usedNames
                )
                let account = Account(
                    id: UUID(),
                    createdAt: Date(),
                    name: resolvedName,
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

    // MARK: - Name disambiguation

    /// Case-insensitive, whitespace-trimmed key for name-collision checks.
    private static func normalize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Returns a name unique against `used`, reserving it as a side effect.
    /// Tries the bare name, then "name (institution)", then numeric suffixes.
    /// Only disambiguates on an actual collision — non-colliding names pass
    /// through untouched.
    private static func disambiguate(
        name: String,
        institution: String,
        against used: inout Set<String>
    ) -> String {
        let base = name.trimmingCharacters(in: .whitespaces)
        func reserve(_ candidate: String) -> String {
            used.insert(normalize(candidate))
            return candidate
        }

        if !used.contains(normalize(base)) { return reserve(base) }

        let inst = institution.trimmingCharacters(in: .whitespaces)
        if !inst.isEmpty {
            let withInst = "\(base) (\(inst))"
            if !used.contains(normalize(withInst)) { return reserve(withInst) }
        }

        var n = 2
        while true {
            let numbered = inst.isEmpty ? "\(base) \(n)" : "\(base) (\(inst) \(n))"
            if !used.contains(normalize(numbered)) { return reserve(numbered) }
            n += 1
        }
    }
}

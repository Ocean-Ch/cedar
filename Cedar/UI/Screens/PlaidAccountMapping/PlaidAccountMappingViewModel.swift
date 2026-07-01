import SwiftUI

// MARK: - PlaidAccountMappingViewModel
// State + operations for Flow B (Map Your Accounts). One row per Plaid
// account, each row toggling between "create a new Cedar account" (the
// default) and "link to an existing account". Confirm is only enabled
// once every row has a resolvable target.
//
// The VM intentionally accepts a raw list of `PlaidAccount` (Plaid API
// model) so the parent flow can hand it straight from `/accounts/get`
// without an intermediate adapter.

@Observable
@MainActor
final class PlaidAccountMappingViewModel {

    // MARK: - Per-row state

    enum TargetKind: String, CaseIterable, Identifiable {
        case createNew
        case linkExisting

        var id: String { rawValue }
        var label: String {
            switch self {
            case .createNew: return "Create new Cedar account"
            case .linkExisting: return "Link to existing account"
            }
        }
    }

    @Observable
    final class Row: Identifiable {
        let id: String          // = PlaidAccount.account_id
        let plaidAccountName: String
        let plaidAccountType: String
        let plaidAccountSubtype: String
        let mask: String?
        let currentBalance: Decimal?
        let currency: String

        var kind: TargetKind
        var existingAccountId: UUID?
        var newAccountName: String
        var newAccountType: AccountType

        init(
            id: String,
            plaidAccountName: String,
            plaidAccountType: String,
            plaidAccountSubtype: String,
            mask: String?,
            currentBalance: Decimal?,
            currency: String,
            kind: TargetKind = .createNew,
            existingAccountId: UUID? = nil,
            newAccountName: String,
            newAccountType: AccountType
        ) {
            self.id = id
            self.plaidAccountName = plaidAccountName
            self.plaidAccountType = plaidAccountType
            self.plaidAccountSubtype = plaidAccountSubtype
            self.mask = mask
            self.currentBalance = currentBalance
            self.currency = currency
            self.kind = kind
            self.existingAccountId = existingAccountId
            self.newAccountName = newAccountName
            self.newAccountType = newAccountType
        }
    }

    // MARK: - State

    let institutionName: String
    let connectionId: UUID
    private(set) var rows: [Row]
    let existingAccounts: [Account]

    var isSaving: Bool = false
    var errorMessage: String?
    var didSave: Bool = false
    var output: SavePlaidAccountMappingUseCase.Output?

    // MARK: - Use cases

    private let saveMapping: SavePlaidAccountMappingUseCase

    // MARK: - Init

    init(
        connectionId: UUID,
        institutionName: String,
        plaidAccounts: [PlaidAccount],
        existingAccounts: [Account],
        saveMapping: SavePlaidAccountMappingUseCase
    ) {
        self.connectionId = connectionId
        self.institutionName = institutionName
        self.existingAccounts = existingAccounts
        self.saveMapping = saveMapping
        self.rows = plaidAccounts.map { acct in
            let cedarType = Self.inferCedarType(plaidType: acct.type, subtype: acct.subtype)
            // Convert through the Double's shortest round-trippable string so
            // the exact decimal is preserved — `Decimal(Double)` leaks binary
            // float error (e.g. 23631.9805 → 23631.98050000000512).
            let balance = acct.balances.current.map { Decimal(string: String($0)) ?? Decimal($0) }
            return Row(
                id: acct.account_id,
                plaidAccountName: acct.name,
                plaidAccountType: acct.type,
                plaidAccountSubtype: acct.subtype ?? "",
                mask: acct.mask,
                currentBalance: balance,
                currency: acct.balances.iso_currency_code ?? AppPreferences.displayCurrencyCode,
                newAccountName: acct.name,
                newAccountType: cedarType
            )
        }
    }

    // MARK: - Validation

    /// Confirm is disabled until every row has a resolvable target.
    var canConfirm: Bool {
        rows.allSatisfy { row in
            switch row.kind {
            case .createNew:
                return !row.newAccountName.trimmingCharacters(in: .whitespaces).isEmpty
            case .linkExisting:
                return row.existingAccountId != nil
            }
        }
    }

    // MARK: - Actions

    func confirm() {
        errorMessage = nil
        guard canConfirm else { return }
        isSaving = true
        defer { isSaving = false }

        let items: [SavePlaidAccountMappingUseCase.Item] = rows.map { row in
            let target: SavePlaidAccountMappingUseCase.CedarTarget = {
                switch row.kind {
                case .createNew:
                    // Debt accounts (.credit, incl. mapped loans) own a
                    // negative live balance in Cedar's sign-based ledger, so
                    // seed the opening balance with the signed value. The
                    // coordinator re-derives this after the initial sync; the
                    // seed only governs the sync-failed path.
                    let raw = row.currentBalance ?? 0
                    let seed = row.newAccountType == .credit ? -raw : raw
                    return .create(
                        name: row.newAccountName,
                        type: row.newAccountType,
                        currency: row.currency,
                        openingBalance: seed
                    )
                case .linkExisting:
                    // canConfirm guarantees existingAccountId is non-nil.
                    return .existing(row.existingAccountId!)
                }
            }()
            return SavePlaidAccountMappingUseCase.Item(
                plaidAccountId: row.id,
                plaidAccountName: row.plaidAccountName,
                plaidAccountType: row.plaidAccountType,
                plaidAccountSubtype: row.plaidAccountSubtype,
                target: target
            )
        }

        do {
            output = try saveMapping.execute(
                .init(connectionId: connectionId, institutionName: institutionName, items: items)
            )
            didSave = true
        } catch let AppError.validationFailed(message) {
            errorMessage = message
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? "Could not save account mapping"
        }
    }

    // MARK: - Helpers

    /// Maps Plaid's account taxonomy onto Cedar's narrower `AccountType`
    /// enum. Defaults to `.chequing` when nothing fits — the user can
    /// adjust on the same screen before confirming.
    static func inferCedarType(plaidType: String, subtype: String?) -> AccountType {
        switch (plaidType.lowercased(), subtype?.lowercased()) {
        case ("credit", _), ("loan", _):
            // Loans (mortgage, student) have no dedicated Cedar type; route
            // them to `.credit` so they group as liabilities and carry a
            // negative live balance, rather than falling through to a positive
            // "chequing" asset that would inflate net worth.
            return .credit
        case ("investment", _), ("brokerage", _):
            return .investment
        case ("depository", let s?) where s.contains("saving"):
            return .savings
        case ("depository", let s?) where s.contains("cash"):
            return .cash
        case ("depository", _):
            return .chequing
        default:
            return .chequing
        }
    }
}

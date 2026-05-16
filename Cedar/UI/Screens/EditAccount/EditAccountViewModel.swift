import SwiftUI

// MARK: - EditAccountViewModel
// Owns UpdateAccountUseCase. Pre-populated with an existing Account.
// Sets didSave = true on success so the View can dismiss.

@Observable
final class EditAccountViewModel {

    // MARK: - Form state

    var name: String
    var selectedType: AccountType
    var selectedCurrency: String

    // MARK: - Read-only display

    let currentBalance: Decimal

    // MARK: - UI state

    var isSaving = false
    var errorMessage: String? = nil
    var didSave = false

    // MARK: - Supported options

    let supportedCurrencies: [String] = ["USD", "EUR", "GBP", "JPY"]

    // MARK: - Private

    private let accountId: UUID
    private let updateAccountUseCase: UpdateAccountUseCase

    // MARK: - Init

    init(
        account: Account,
        liveBalance: Decimal,
        updateAccountUseCase: UpdateAccountUseCase
    ) {
        self.accountId = account.id
        self.name = account.name
        self.selectedType = account.type
        self.selectedCurrency = account.currency
        self.currentBalance = liveBalance
        self.updateAccountUseCase = updateAccountUseCase
    }

    // MARK: - Save

    @MainActor
    func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Account name is required."
            return
        }

        isSaving = true
        errorMessage = nil
        do {
            _ = try updateAccountUseCase.execute(.init(
                id: accountId,
                name: trimmedName,
                type: selectedType,
                currency: selectedCurrency
            ))
            didSave = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }
}

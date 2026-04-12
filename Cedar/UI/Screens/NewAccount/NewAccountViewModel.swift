import SwiftUI

// MARK: - NewAccountViewModel
// Owns CreateAccountUseCase. Exposed as a sheet — sets didSave = true on success.

@Observable
final class NewAccountViewModel {

    // MARK: - Form state

    var name: String = ""
    var selectedType: AccountType = .chequing
    var selectedCurrency: String = "USD"
    var openingBalanceText: String = "0.00"

    // MARK: - UI state

    var isSaving = false
    var errorMessage: String? = nil
    var didSave = false

    // MARK: - Supported options

    let supportedCurrencies: [String] = ["USD", "EUR", "GBP", "JPY"]

    // MARK: - Use Cases

    private let createAccountUseCase: CreateAccountUseCase

    // MARK: - Init

    init(container: DependencyContainer) {
        self.createAccountUseCase = container.createAccount
    }

    // MARK: - Save

    @MainActor
    func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Account name is required."
            return
        }

        guard let openingBalance = parseOpeningBalance(openingBalanceText) else {
            errorMessage = "Enter a valid opening balance."
            return
        }

        isSaving = true
        errorMessage = nil
        do {
            _ = try createAccountUseCase.execute(.init(
                name: trimmedName,
                type: selectedType,
                currency: selectedCurrency,
                openingBalance: openingBalance
            ))
            didSave = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    // MARK: - Reset

    @MainActor
    func reset() {
        name = ""
        selectedType = .chequing
        selectedCurrency = "USD"
        openingBalanceText = "0.00"
        isSaving = false
        errorMessage = nil
        didSave = false
    }

    // MARK: - Helpers

    private func parseOpeningBalance(_ text: String) -> Decimal? {
        let cleaned = text
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if cleaned.isEmpty { return 0 }
        return Decimal(string: cleaned)
    }
}

// MARK: - Preview support

extension NewAccountViewModel {
    static var preview: NewAccountViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        return NewAccountViewModel(container: container)
    }
}

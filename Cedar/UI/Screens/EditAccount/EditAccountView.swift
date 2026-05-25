import SwiftUI

// MARK: - EditAccountView
// Presented as a .sheet modal from the Accounts screen. Mirrors
// NewAccountView's field language; the only structural difference is the
// "Current Balance" card, which is read-only because live balance is
// derived from the ledger (the user can't edit it here — they have to log
// a transaction). Chrome (header, footer, sizing, dismiss-on-save) is
// delegated to FormSheet.

struct EditAccountView: View {
    @State private var viewModel: EditAccountViewModel

    init(viewModel: EditAccountViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        FormSheet(
            title: "Edit Account",
            size: .standard,
            isSaving: viewModel.isSaving,
            errorMessage: viewModel.errorMessage,
            primaryLabel: "Save Changes",
            primaryAction: { viewModel.save() },
            didSave: viewModel.didSave
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                nameField

                HStack(alignment: .top, spacing: AppSpacing.md) {
                    accountTypeField
                    currencyField
                }

                currentBalanceCard
            }
        }
        .tint(Color.appPrimary)
    }
}

// MARK: - Fields

private extension EditAccountView {
    var nameField: some View {
        FormField(label: "Account Name") {
            TextField("e.g. Personal Checking", text: $viewModel.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .textFieldStyle(.plain)
        }
    }

    var accountTypeField: some View {
        SearchableSinglePicker(
            items: AccountType.allCases,
            selection: $viewModel.selectedType,
            id: \.self,
            label: "Account Type",
            placeholder: "Select Type",
            name: \.formDisplayName,
            searchable: false
        )
    }

    var currencyField: some View {
        SearchableSinglePicker(
            items: viewModel.supportedCurrencies,
            selection: $viewModel.selectedCurrency,
            id: \.self,
            label: "Currency",
            placeholder: "Select Currency",
            name: { "\($0) — \(currencyName(for: $0))" },
            searchable: false
        )
    }

    /// Read-only echo of the live balance — the user changes this by logging
    /// transactions, not by editing the field. Same hero-amount language as
    /// NewAccount's opening balance so the two screens read as a pair.
    var currentBalanceCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Current Balance")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HeroAmountField(
                mode: .readOnly(
                    formatted: viewModel.currentBalance.formatted(.number.precision(.fractionLength(2)))
                )
            )

            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.6))
                .frame(height: 1)
                .padding(.top, AppSpacing.xs)

            Text("Updated automatically through transactions.")
                .font(.appBody)
                .italic()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.75))
                .padding(.top, AppSpacing.xs)
        }
    }

    func currencyName(for code: String) -> String {
        switch code {
        case "USD": "Dollar"
        case "EUR": "Euro"
        case "GBP": "Pound"
        case "JPY": "Yen"
        default: code
        }
    }
}

// MARK: - Preview

#Preview("EditAccountView") {
    let account = Account(
        id: UUID(), createdAt: .now, name: "Premier Checking",
        type: .chequing, currency: "USD", openingBalance: 42850.00
    )
    let db = try! AppDatabase.makeInMemory()
    let container = DependencyContainer(db: db)
    EditAccountView(viewModel: EditAccountViewModel(
        account: account,
        liveBalance: 43_127.32,
        updateAccountUseCase: container.updateAccount
    ))
        .frame(width: 760, height: 640)
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

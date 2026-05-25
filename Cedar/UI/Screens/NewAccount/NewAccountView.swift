import SwiftUI

// MARK: - NewAccountView
// Presented as a .sheet modal from the Accounts screen. Chrome (header,
// footer, sizing, dismiss-on-save) is delegated to FormSheet; the body
// uses the shared FormField vocabulary and SearchableSinglePicker for type
// / currency selection so it reads identically to the other modal forms.

struct NewAccountView: View {
    @State private var viewModel: NewAccountViewModel

    init(viewModel: NewAccountViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        FormSheet(
            title: "New Account",
            size: .standard,
            isSaving: viewModel.isSaving,
            errorMessage: viewModel.errorMessage,
            primaryLabel: "Save Account",
            primaryAction: { viewModel.save() },
            didSave: viewModel.didSave
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                nameField

                HStack(alignment: .top, spacing: AppSpacing.md) {
                    accountTypeField
                    currencyField
                }

                initialBalanceCard
            }
        }
        .tint(Color.appPrimary)
    }
}

// MARK: - Fields

private extension NewAccountView {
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

    /// Same hero-amount language NewTransaction uses for its transaction
    /// amount — label above, ghost $ + serif digits, hairline underneath,
    /// caveat as a quiet italic caption. Keeps the opening balance in the
    /// form's vertical rhythm instead of walling it off in a tinted card.
    var initialBalanceCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Initial Balance")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HeroAmountField(mode: .editable(text: $viewModel.openingBalanceText))

            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.6))
                .frame(height: 1)
                .padding(.top, AppSpacing.xs)

            Text("Recorded as of today's date.")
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

// MARK: - AccountType display names

extension AccountType {
    var formDisplayName: String {
        switch self {
        case .chequing:   "Checking"
        case .savings:    "Savings"
        case .investment: "Investment"
        case .credit:     "Credit Card"
        case .cash:       "Cash"
        }
    }
}

// MARK: - Preview

#Preview("NewAccountView") {
    NewAccountView(viewModel: .preview)
        .frame(width: 760, height: 640)
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

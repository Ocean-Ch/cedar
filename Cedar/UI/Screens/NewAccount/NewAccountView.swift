import SwiftUI

// MARK: - NewAccountView
// Presented as a .sheet modal from the Accounts screen. Chrome (header,
// footer, sizing, dismiss-on-save) is delegated to FormSheet; the body
// uses the shared FormField vocabulary and AppDropdown for type / currency
// selection so it reads identically to the other modal forms.

struct NewAccountView: View {
    @State private var viewModel: NewAccountViewModel

    @State private var showTypeDropdown = false
    @State private var showCurrencyDropdown = false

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
        AppDropdown(isOpen: $showTypeDropdown, minWidth: 240) {
            FormField(label: "Account Type", isInteractive: true) {
                dropdownTrigger(
                    text: viewModel.selectedType.formDisplayName,
                    isOpen: showTypeDropdown
                )
            }
        } content: {
            ForEach(AccountType.allCases, id: \.rawValue) { type in
                AppDropdownRow(
                    isSelected: viewModel.selectedType == type,
                    action: {
                        viewModel.selectedType = type
                        showTypeDropdown = false
                    }
                ) {
                    Text(type.formDisplayName)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                }
            }
        }
    }

    var currencyField: some View {
        AppDropdown(isOpen: $showCurrencyDropdown, minWidth: 240) {
            FormField(label: "Currency", isInteractive: true) {
                dropdownTrigger(
                    text: "\(viewModel.selectedCurrency) — \(currencyName(for: viewModel.selectedCurrency))",
                    isOpen: showCurrencyDropdown
                )
            }
        } content: {
            ForEach(viewModel.supportedCurrencies, id: \.self) { code in
                AppDropdownRow(
                    isSelected: viewModel.selectedCurrency == code,
                    action: {
                        viewModel.selectedCurrency = code
                        showCurrencyDropdown = false
                    }
                ) {
                    Text("\(code) — \(currencyName(for: code))")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                }
            }
        }
    }

    func dropdownTrigger(text: String, isOpen: Bool) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Text(text)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down")
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .rotationEffect(.degrees(isOpen ? 180 : 0))
                .animation(.easeInOut(duration: 0.15), value: isOpen)
        }
    }

    /// Opening balance gets its own tinted card so the act of declaring an
    /// account's starting value reads as a one-time statement, not a regular
    /// field. The hero serif amount is intentional. The shared sanitizer
    /// and HeroAmountField extraction land in a follow-up commit.
    var initialBalanceCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Initial Balance")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                Text("$")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimaryContainer.opacity(0.8))
                TextField("0.00", text: $viewModel.openingBalanceText)
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appPrimary)
                    .textFieldStyle(.plain)
            }

            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "info.circle.fill")
                    .imageScale(.small)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                Text("This balance will be recorded as of today's date.")
                    .font(.appBody)
                    .italic()
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))
            }
        }
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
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

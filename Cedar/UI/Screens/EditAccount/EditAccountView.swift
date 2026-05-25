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

    @State private var showTypeDropdown = false
    @State private var showCurrencyDropdown = false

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

    /// Read-only echo of the live balance — the user changes this by logging
    /// transactions, not by editing the field. Same tinted-card treatment as
    /// NewAccount's opening balance so the two screens read as a pair.
    var currentBalanceCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Current Balance")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                Text("$")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimaryContainer.opacity(0.8))
                Text(viewModel.currentBalance.formatted(.number.precision(.fractionLength(2))))
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appPrimary)
            }

            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "info.circle.fill")
                    .imageScale(.small)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                Text("Balance is updated automatically through transactions.")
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

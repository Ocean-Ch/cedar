import SwiftUI

// MARK: - EditAccountView
// Presented as a .sheet modal from the Accounts screen.
// Mirrors NewAccountView layout — same field order, same footer actions.

struct EditAccountView: View {
    @State private var viewModel: EditAccountViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: EditAccountViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            content
            footerActions
        }
        .frame(minWidth: 620, idealWidth: 680, minHeight: 560, idealHeight: 620)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .onChange(of: viewModel.didSave) { _, didSave in
            if didSave { dismiss() }
        }
    }
}

// MARK: - Content

private extension EditAccountView {
    var content: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            HStack(alignment: .top) {
                Text("Edit Account")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appOnSurface)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .imageScale(.medium)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Account Name")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)

                TextField("e.g. Personal Checking", text: $viewModel.name)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, AppSpacing.md)
                    .padding(.vertical, AppSpacing.sm + 2)
                    .background(Color.clear)
                    .overlay {
                        RoundedRectangle(cornerRadius: AppRadius.lg)
                            .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
                    }
            }

            HStack(alignment: .top, spacing: AppSpacing.md) {
                accountTypeField
                currencyField
            }

            currentBalanceCard

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.appBody)
                    .foregroundStyle(Color.appError)
            }
        }
        .padding(AppSpacing.xl)
    }

    var accountTypeField: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Account Type")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            Menu {
                ForEach(AccountType.allCases, id: \.rawValue) { type in
                    Button(type.formDisplayName) {
                        viewModel.selectedType = type
                    }
                }
            } label: {
                menuFieldLabel(viewModel.selectedType.formDisplayName)
            }
        }
        .frame(maxWidth: .infinity)
    }

    var currencyField: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Currency")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            Menu {
                ForEach(viewModel.supportedCurrencies, id: \.self) { code in
                    Button("\(code) — \(currencyName(for: code))") {
                        viewModel.selectedCurrency = code
                    }
                }
            } label: {
                menuFieldLabel("\(viewModel.selectedCurrency) — \(currencyName(for: viewModel.selectedCurrency))")
            }
        }
        .frame(maxWidth: .infinity)
    }

    func menuFieldLabel(_ text: String) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Text(text)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)
            Spacer()
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm + 2)
        .background(Color.clear)
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
        }
    }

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

// MARK: - Footer actions

private extension EditAccountView {
    var footerActions: some View {
        HStack {
            Spacer()

            Button("Cancel") {
                dismiss()
            }
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .buttonStyle(.plain)

            AppButton(
                label: viewModel.isSaving ? "Saving..." : "Save Changes",
                variant: .primary,
                action: { viewModel.save() }
            )
            .disabled(viewModel.isSaving)
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.vertical, AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
    }
}

// MARK: - AccountType form display names

private extension AccountType {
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

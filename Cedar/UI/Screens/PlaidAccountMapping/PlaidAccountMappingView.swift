import SwiftUI

// MARK: - PlaidAccountMappingView
// Flow B's modal sheet. For each Plaid account, the user toggles between
// "create new" (default — the row pre-fills with Plaid's account name and
// an inferred Cedar account type) and "link to existing" (a picker over
// the user's current Cedar accounts). Confirm is disabled until every row
// has a resolvable target.
//
// Cards mimic the rest of the modal vocabulary (FormSheet shell, ledger
// inputs, capsule pill button) so this feels at home next to the other
// modal forms.

struct PlaidAccountMappingView: View {

    @State private var viewModel: PlaidAccountMappingViewModel

    init(viewModel: PlaidAccountMappingViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        FormSheet(
            title: "Map Your Accounts",
            size: .tall,
            isSaving: viewModel.isSaving,
            errorMessage: viewModel.errorMessage,
            primaryLabel: "Confirm",
            primaryAction: { viewModel.confirm() },
            didSave: viewModel.didSave
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                header
                ForEach(viewModel.rows) { row in
                    rowCard(row)
                }
            }
        }
        .tint(Color.appPrimary)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(viewModel.institutionName)
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)
            Text("We found \(viewModel.rows.count) \(viewModel.rows.count == 1 ? "account" : "accounts"). Choose where each one should land in Cedar.")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }

    // MARK: - Row card

    private func rowCard(_ row: PlaidAccountMappingViewModel.Row) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            rowHeader(row)
            Divider().overlay(Color.appOutlineVariant.opacity(0.4))
            kindPicker(row)
            switch row.kind {
            case .createNew:
                createNewFields(row)
            case .linkExisting:
                linkExistingFields(row)
            }
        }
        .padding(AppSpacing.lg)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .stroke(Color.appOutlineVariant.opacity(0.5), lineWidth: 1)
        )
    }

    private func rowHeader(_ row: PlaidAccountMappingViewModel.Row) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: "building.columns")
                .imageScale(.large)
                .foregroundStyle(Color.appPrimary)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: AppSpacing.xs) {
                    Text(row.plaidAccountName)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                    if let mask = row.mask, !mask.isEmpty {
                        Text("·\(mask)")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                }
                Text(taxonomyLine(row))
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            Spacer()
            if let balance = row.currentBalance {
                Text(formatted(balance, currency: row.currency))
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
            }
        }
    }

    private func taxonomyLine(_ row: PlaidAccountMappingViewModel.Row) -> String {
        let pieces = [row.plaidAccountType, row.plaidAccountSubtype]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return pieces.joined(separator: " · ")
    }

    private func kindPicker(_ row: PlaidAccountMappingViewModel.Row) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            ForEach(PlaidAccountMappingViewModel.TargetKind.allCases) { kind in
                Button {
                    row.kind = kind
                } label: {
                    HStack(spacing: AppSpacing.sm) {
                        Image(systemName: row.kind == kind ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(row.kind == kind ? Color.appPrimary : Color.appOnSurfaceVariant)
                        Text(kind.label)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func createNewFields(_ row: PlaidAccountMappingViewModel.Row) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            FormField(label: "Cedar account name") {
                TextField("Account name", text: bindingForName(row))
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
            }
            SearchableSinglePicker(
                items: AccountType.allCases,
                selection: bindingForType(row),
                id: \.self,
                label: "Type",
                placeholder: "Select type",
                name: \.formDisplayName,
                searchable: false
            )
        }
    }

    @ViewBuilder
    private func linkExistingFields(_ row: PlaidAccountMappingViewModel.Row) -> some View {
        if viewModel.existingAccounts.isEmpty {
            Text("No existing Cedar accounts. Create a new one above.")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
        } else {
            SearchableSinglePicker(
                items: viewModel.existingAccounts,
                selectedId: bindingForExisting(row),
                id: \.id,
                label: "Existing account",
                placeholder: "Select account",
                name: { $0.name },
                searchable: true
            )
        }
    }

    // MARK: - Bindings
    // The Row class is @Observable so plain Bindings to its properties
    // would route through SwiftUI's tracking. We're already on @MainActor,
    // so building bindings explicitly per-field is fine and keeps the view
    // simple.

    private func bindingForName(_ row: PlaidAccountMappingViewModel.Row) -> Binding<String> {
        Binding(get: { row.newAccountName }, set: { row.newAccountName = $0 })
    }

    private func bindingForType(_ row: PlaidAccountMappingViewModel.Row) -> Binding<AccountType> {
        Binding(get: { row.newAccountType }, set: { row.newAccountType = $0 })
    }

    private func bindingForExisting(_ row: PlaidAccountMappingViewModel.Row) -> Binding<UUID?> {
        Binding(get: { row.existingAccountId }, set: { row.existingAccountId = $0 })
    }

    // MARK: - Formatting

    private func formatted(_ amount: Decimal, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: amount as NSDecimalNumber) ?? "\(amount)"
    }
}

import SwiftUI

// MARK: - RuleEditorView
// Create/edit form for one categorization rule, presented as a .sheet from
// RulesView (management screen) or TransactionsView ("Always categorize like
// this…"). Chrome is delegated to FormSheet. Condition rows AND together;
// the live footer previews how many existing transactions would match.

struct RuleEditorView: View {
    @State private var viewModel: RuleEditorViewModel

    init(viewModel: RuleEditorViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        FormSheet(
            title: viewModel.headerTitle,
            size: .standard,
            isSaving: viewModel.isSaving,
            errorMessage: viewModel.errorMessage,
            primaryLabel: viewModel.saveButtonLabel,
            primaryAction: { viewModel.save() },
            didSave: viewModel.didSave,
            startsFocused: !viewModel.isEditing
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                nameField
                conditionsSection
                actionSection
                if viewModel.actionKind != .transferToAccount {
                    reapplySection
                }
                previewSection
            }
        }
        .tint(Color.appPrimary)
        .onAppear { viewModel.load() }
    }
}

// MARK: - Name

private extension RuleEditorView {
    var nameField: some View {
        FormField(label: "Name") {
            TextField("e.g. Costco is groceries", text: $viewModel.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .textFieldStyle(.plain)
        }
    }
}

// MARK: - Conditions

private extension RuleEditorView {
    var conditionsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(viewModel.conditions.count > 1 ? "When all of these match" : "When")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            VStack(spacing: AppSpacing.sm) {
                ForEach($viewModel.conditions) { $draft in
                    conditionRow($draft)
                }
            }

            Button {
                viewModel.addCondition()
            } label: {
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: "plus")
                        .imageScale(.small)
                        .fontWeight(.regular)
                    Text("Add Condition")
                }
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            }
            .buttonStyle(.plain)
        }
    }

    func conditionRow(_ draft: Binding<RuleEditorViewModel.ConditionDraft>) -> some View {
        HStack(spacing: AppSpacing.sm) {
            dropdownPill(label: draft.wrappedValue.kind.label) {
                ForEach(RuleEditorViewModel.ConditionKind.allCases) { kind in
                    Button(kind.label) { draft.wrappedValue.kind = kind }
                }
            }

            conditionValueField(draft)

            if viewModel.conditions.count > 1 {
                Button {
                    viewModel.removeCondition(draft.wrappedValue.id)
                } label: {
                    Image(systemName: "xmark")
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Remove condition")
            }
        }
    }

    @ViewBuilder
    func conditionValueField(_ draft: Binding<RuleEditorViewModel.ConditionDraft>) -> some View {
        let kind = draft.wrappedValue.kind
        if kind.needsText {
            valueCapsule {
                TextField("text", text: draft.text)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
            }
        } else if kind.needsAmount {
            valueCapsule {
                TextField("amount (expenses are negative)", text: draft.amount)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
            }
        } else if kind.needsAccount {
            dropdownPill(
                label: viewModel.accounts.first(where: { $0.id == draft.wrappedValue.accountId })?.name
                    ?? "Choose account…"
            ) {
                ForEach(viewModel.accounts) { account in
                    Button(account.name) { draft.wrappedValue.accountId = account.id }
                }
            }
            Spacer(minLength: 0)
        } else {
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Action

private extension RuleEditorView {
    var actionSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Then")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            SegmentedPillPicker<RuleEditorViewModel.ActionKind>(
                segments: viewModel.availableActionKinds.map {
                    .init(label: $0.label, value: $0)
                },
                selection: $viewModel.actionKind
            )
            .frame(maxWidth: viewModel.availableActionKinds.count > 3 ? 560 : 420, alignment: .leading)

            actionValueField
        }
    }

    @ViewBuilder
    var actionValueField: some View {
        switch viewModel.actionKind {
        case .setCategory:
            dropdownPill(label: selectedCategoryLabel) {
                ForEach(viewModel.categories) { category in
                    Button {
                        viewModel.selectedCategoryId = category.id
                    } label: {
                        Label(category.name, systemImage: category.icon)
                    }
                }
            }
        case .addTag:
            if viewModel.tags.isEmpty {
                Text("No tags yet — create one from a transaction first.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            } else {
                dropdownPill(
                    label: viewModel.tags.first(where: { $0.id == viewModel.selectedTagId })?.name
                        ?? "Choose tag…"
                ) {
                    ForEach(viewModel.tags) { tag in
                        Button(tag.name) { viewModel.selectedTagId = tag.id }
                    }
                }
            }
        case .setMerchantName:
            valueCapsule {
                TextField("new merchant name", text: $viewModel.renameTo)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
            }
        case .transferToAccount:
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                dropdownPill(
                    label: viewModel.transferDestinations.first(where: { $0.id == viewModel.selectedDestinationId })?.name
                        ?? "Choose account…"
                ) {
                    ForEach(viewModel.transferDestinations) { account in
                        Button(account.name) { viewModel.selectedDestinationId = account.id }
                    }
                }
                Text("Matching payments out of your accounts are recorded as money moved into this account, so they stop counting as spending. Its balance still comes from the institution.")
                    .appCaptionStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    var selectedCategoryLabel: String {
        viewModel.categories.first(where: { $0.id == viewModel.selectedCategoryId })?.name
            ?? "Choose category…"
    }
}

// MARK: - Re-apply

private extension RuleEditorView {
    var reapplySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Toggle(isOn: $viewModel.reapplyToAuto) {
                Text("Also re-apply to auto-categorized transactions")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
            }
            #if os(macOS)
            .toggleStyle(.checkbox)
            #endif

            Text("Saving always categorizes matching transactions that have no category yet. This additionally re-derives ones categorized automatically. Categories you set yourself are never changed.")
                .appCaptionStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Preview

private extension RuleEditorView {
    /// Live "would affect" count against existing transactions, with a few
    /// sample merchants so the user can sanity-check the condition before
    /// committing.
    var previewSection: some View {
        let matches = viewModel.matchingTransactions
        return VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(previewLabel(matches.count))
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            if !matches.isEmpty {
                Text(matches.prefix(3).map(\.merchant).joined(separator: " · "))
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .lineLimit(1)
            }
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    func previewLabel(_ count: Int) -> String {
        guard viewModel.builtCondition != nil else {
            return "Complete the condition to preview matches."
        }
        switch count {
        case 0:  return "Matches no existing transactions."
        case 1:  return "Matches 1 existing transaction:"
        default: return "Matches \(count) existing transactions:"
        }
    }
}

// MARK: - Shared field chrome

private extension RuleEditorView {
    /// Capsule-backed dropdown trigger — same visual vocabulary as the sort
    /// menu on Categories.
    func dropdownPill<Content: View>(
        label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Menu {
            content()
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Text(label)
                    .font(.appBody)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.thin)
            }
            .foregroundStyle(Color.appOnSurface)
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs + 1)
            .background(Capsule().fill(Color.appSurfaceContainerLow))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    func valueCapsule<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs + 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Capsule().fill(Color.appSurfaceContainerLow))
    }
}

// MARK: - Preview

#Preview("RuleEditorView") {
    RuleEditorView(viewModel: .preview)
        .frame(width: 680, height: 640)
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

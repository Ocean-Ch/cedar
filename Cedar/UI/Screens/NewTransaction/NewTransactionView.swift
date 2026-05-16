import SwiftUI

// MARK: - NewTransactionView
// Presented as a .sheet modal. Single column, premium minimal layout
// inspired by the Wealthsimple input language: hero amount, bordered pill
// fields with floating labels above the value, in-house dropdowns and
// calendar popovers (no native macOS Menu / .graphical DatePicker). Receipt
// attachment is a compact inline pill at the bottom.

struct NewTransactionView: View {
    @State private var viewModel: NewTransactionViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showDatePopover = false
    @State private var showCategoryDropdown = false
    @State private var showAccountDropdown = false
    @State private var showTagsDropdown = false
    @State private var showFrequencyDropdown = false
    @State private var showEndDatePopover = false
    @FocusState private var focusedField: FocusedField?

    private enum FocusedField: Hashable {
        case amount, payee, memo
    }

    init(viewModel: NewTransactionViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    kindToggleSection
                    amountSection
                    essentialsSection
                    contextSection
                    recurrenceSection

                    Divider()
                        .overlay(Color.appOutlineVariant.opacity(0.4))
                        .padding(.vertical, AppSpacing.xs)

                    tagsSection
                    memoSection
                    receiptAttachRow
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.vertical, AppSpacing.lg)
            }
            footerActions
        }
        .frame(minWidth: 620, idealWidth: 660, minHeight: 640, idealHeight: 720)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .tint(Color.appPrimary)
        .onAppear { viewModel.load() }
        .onChange(of: viewModel.didSave) { _, saved in
            if saved { dismiss() }
        }
    }
}

// MARK: - Header

private extension NewTransactionView {
    var header: some View {
        HStack(alignment: .center) {
            Text(viewModel.headerTitle)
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
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.top, AppSpacing.lg)
        .padding(.bottom, AppSpacing.md)
    }
}

// MARK: - Kind toggle (Expense / Income)

private extension NewTransactionView {
    var kindToggleSection: some View {
        HStack(spacing: 0) {
            kindToggleButton(label: "Expense", isExpense: true)
            kindToggleButton(label: "Income",  isExpense: false)
        }
        .padding(3)
        .background(Color.appSurfaceContainerLow)
        .clipShape(Capsule())
        .frame(maxWidth: 240, alignment: .leading)
    }

    func kindToggleButton(label: String, isExpense: Bool) -> some View {
        let isSelected = viewModel.isExpense == isExpense
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                viewModel.isExpense = isExpense
            }
        } label: {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(isSelected ? Color.appOnPrimary : Color.appOnSurfaceVariant)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.xs + 1)
                .background(
                    Capsule().fill(isSelected ? Color.appPrimary : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
    }
}

// MARK: - Amount (hero)

private extension NewTransactionView {
    var amountSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Transaction Amount")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                Text("$")
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appPrimary.opacity(0.35))

                TextField("0.00", text: $viewModel.amountText)
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appPrimary)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .amount)
                    .onChange(of: viewModel.amountText) { _, newValue in
                        let sanitized = sanitizeAmount(newValue)
                        if sanitized != newValue { viewModel.amountText = sanitized }
                    }
            }

            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.6))
                .frame(height: 1)
                .padding(.top, AppSpacing.xs)
        }
    }

    /// Strips non-numeric input, accepts a single decimal point, and caps
    /// the fractional component at 2 digits. Comma is normalized to period
    /// so locales that paste 12,34 still land on 12.34.
    func sanitizeAmount(_ raw: String) -> String {
        var seenDot = false
        var afterDot = 0
        var out = ""
        for ch in raw {
            if ch.isNumber {
                if seenDot {
                    if afterDot < 2 {
                        out.append(ch)
                        afterDot += 1
                    }
                } else {
                    out.append(ch)
                }
            } else if (ch == "." || ch == ",") && !seenDot {
                seenDot = true
                out.append(".")
            }
        }
        return out
    }
}

// MARK: - Essentials (Payee + Category)

private extension NewTransactionView {
    var essentialsSection: some View {
        VStack(spacing: AppSpacing.md) {
            FormField(label: viewModel.merchantFieldLabel) {
                TextField(viewModel.merchantPlaceholder, text: $viewModel.merchant)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .payee)
            }

            categoryDropdown
        }
    }

    var categoryDropdown: some View {
        AppDropdown(isOpen: $showCategoryDropdown, minWidth: 280) {
            FormField(label: "Category", isInteractive: true) {
                HStack(spacing: AppSpacing.sm) {
                    if let cat = viewModel.selectedCategory {
                        Image(systemName: cat.icon)
                            .imageScale(.small)
                            .foregroundStyle(Color(hex: cat.color))
                        Text(cat.name)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                    } else {
                        Text("Select Category")
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.55))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .rotationEffect(.degrees(showCategoryDropdown ? 180 : 0))
                        .animation(.easeInOut(duration: 0.15), value: showCategoryDropdown)
                }
            }
        } content: {
            AppDropdownRow(
                isSelected: viewModel.selectedCategoryId == nil,
                action: {
                    viewModel.selectedCategoryId = nil
                    showCategoryDropdown = false
                }
            ) {
                Text("None")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            ForEach(viewModel.filteredCategories) { category in
                AppDropdownRow(
                    isSelected: viewModel.selectedCategoryId == category.id,
                    action: {
                        viewModel.selectedCategoryId = category.id
                        showCategoryDropdown = false
                    }
                ) {
                    Image(systemName: category.icon)
                        .imageScale(.small)
                        .foregroundStyle(Color(hex: category.color))
                        .frame(width: 18)
                    Text(category.name)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                }
            }
        }
    }
}

// MARK: - Context (Date + Account)

private extension NewTransactionView {
    var contextSection: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            dateField
            accountDropdown
        }
    }

    var dateField: some View {
        Button {
            showDatePopover.toggle()
        } label: {
            FormField(label: "Date", isInteractive: true) {
                HStack(spacing: AppSpacing.sm) {
                    Text(viewModel.date.formatted(.dateTime.month(.wide).day().year()))
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                    Spacer(minLength: 0)
                    Image(systemName: "calendar")
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showDatePopover, arrowEdge: .bottom) {
            AppCalendar(selection: $viewModel.date)
        }
    }

    var accountDropdown: some View {
        AppDropdown(isOpen: $showAccountDropdown, minWidth: 260) {
            FormField(label: "Account", isInteractive: true) {
                HStack(spacing: AppSpacing.sm) {
                    Text(viewModel.selectedAccount?.name ?? "Select Account")
                        .font(.appBody)
                        .foregroundStyle(
                            viewModel.selectedAccount != nil
                                ? Color.appOnSurface
                                : Color.appOnSurfaceVariant.opacity(0.55)
                        )
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .rotationEffect(.degrees(showAccountDropdown ? 180 : 0))
                        .animation(.easeInOut(duration: 0.15), value: showAccountDropdown)
                }
            }
        } content: {
            ForEach(viewModel.accounts) { account in
                AppDropdownRow(
                    isSelected: viewModel.selectedAccountId == account.id,
                    action: {
                        viewModel.selectedAccountId = account.id
                        showAccountDropdown = false
                    }
                ) {
                    Text(account.name)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                }
            }
        }
    }
}

// MARK: - Recurrence
// Collapsible "Repeats" panel. The disclosure header *is* the recurrence
// toggle — expanding the panel marks the transaction recurring; collapsing
// it clears the flag. Lets the form stay compact for the 95% case.

private extension NewTransactionView {
    var recurrenceSection: some View {
        VStack(spacing: 0) {
            recurrenceHeader
            if viewModel.isRepeating {
                recurrenceBody
                    .padding(.top, AppSpacing.md)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(AppSpacing.md)
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.isRepeating)
    }

    var recurrenceHeader: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                viewModel.isRepeating.toggle()
            }
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Text("Repeats")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Spacer(minLength: 0)
                Text(viewModel.isRepeating ? viewModel.frequency.label : "Off")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .rotationEffect(.degrees(viewModel.isRepeating ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var recurrenceBody: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Frequency")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                frequencyPicker
            }

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Ends")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                endsRow
            }
        }
    }

    var frequencyPicker: some View {
        HStack(spacing: 0) {
            ForEach(RecurrenceFrequency.allCases, id: \.rawValue) { freq in
                let isSelected = viewModel.frequency == freq
                Button {
                    viewModel.frequency = freq
                } label: {
                    Text(freq.label)
                        .appLabelStyle()
                        .foregroundStyle(isSelected ? Color.appOnPrimary : Color.appOnSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AppSpacing.xs + 1)
                        .background(
                            Capsule().fill(isSelected ? Color.appPrimary : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .contentShape(Capsule())
            }
        }
        .padding(3)
        .background(Color.appSurfaceContainerLow)
        .clipShape(Capsule())
    }

    var endsRow: some View {
        HStack(spacing: AppSpacing.sm) {
            endsModePill(label: "Never",   active: !viewModel.endsOnDate) {
                viewModel.endsOnDate = false
            }
            endsModePill(label: "On date", active: viewModel.endsOnDate) {
                viewModel.endsOnDate = true
            }

            if viewModel.endsOnDate {
                Button {
                    showEndDatePopover.toggle()
                } label: {
                    HStack(spacing: AppSpacing.xs) {
                        Text(viewModel.endDate.formatted(.dateTime.month(.abbreviated).day().year()))
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                        Image(systemName: "calendar")
                            .imageScale(.small)
                            .fontWeight(.thin)
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                    .padding(.horizontal, AppSpacing.sm)
                    .padding(.vertical, AppSpacing.xs)
                    .overlay {
                        Capsule().stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showEndDatePopover, arrowEdge: .bottom) {
                    AppCalendar(selection: $viewModel.endDate)
                }
            }
        }
    }

    func endsModePill(label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(active ? Color.appOnPrimary : Color.appOnSurface)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.xs + 1)
                .background(Capsule().fill(active ? Color.appPrimary : Color.appSurfaceContainerLow))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tags

private extension NewTransactionView {
    var tagsSection: some View {
        AppDropdown(isOpen: $showTagsDropdown, minWidth: 280) {
            FormField(label: "Tags", isInteractive: true) {
                HStack(spacing: AppSpacing.sm) {
                    if viewModel.selectedTags.isEmpty {
                        Text(viewModel.tags.isEmpty ? "No tags yet" : "Select tags")
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.55))
                    } else {
                        // Compact, comma-joined preview in the trigger; full
                        // chips with remove controls render below.
                        Text(viewModel.selectedTags.map(\.name).joined(separator: ", "))
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .rotationEffect(.degrees(showTagsDropdown ? 180 : 0))
                        .animation(.easeInOut(duration: 0.15), value: showTagsDropdown)
                }
            }
        } content: {
            if viewModel.tags.isEmpty {
                Text("No tags yet — create one from the Tags screen.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(.horizontal, AppSpacing.md)
                    .padding(.vertical, AppSpacing.sm)
            } else {
                ForEach(viewModel.tags) { tag in
                    AppDropdownRow(
                        isSelected: viewModel.selectedTagIds.contains(tag.id),
                        // Multi-select: toggle without dismissing.
                        action: { viewModel.toggleTag(tag.id) }
                    ) {
                        Text(tag.name)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                    }
                }
            }
        }
    }
}

// MARK: - Memo

private extension NewTransactionView {
    var memoSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Note")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            AppTextField(
                placeholder: "Optional reflection on this transaction",
                text: $viewModel.memo,
                isMultiline: true
            )
            .focused($focusedField, equals: .memo)
        }
    }
}

// MARK: - Receipt attach (compact inline)

private extension NewTransactionView {
    var receiptAttachRow: some View {
        Button {
            // Phase 2: open file picker. Visual affordance only for now.
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: "paperclip")
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Text("Attach receipt")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm + 2)
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.lg)
                    .stroke(
                        Color.appOutlineVariant.opacity(0.5),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Footer actions

private extension NewTransactionView {
    var footerActions: some View {
        HStack(spacing: AppSpacing.md) {
            if let error = viewModel.errorMessage {
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(Color.appError)
                    Text(error)
                        .font(.appBody)
                        .foregroundStyle(Color.appError)
                        .lineLimit(2)
                }
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }

            Spacer(minLength: 0)

            Button("Cancel") {
                dismiss()
            }
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .buttonStyle(.plain)

            AppButton(
                label: viewModel.isSaving ? "Saving..." : viewModel.saveButtonLabel,
                variant: .primary,
                action: { viewModel.save() }
            )
            .disabled(viewModel.isSaving)
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.vertical, AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.3))
                .frame(height: 1)
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.errorMessage)
    }
}

// MARK: - FormField
// Bordered pill with the label sitting on top and the control below. One
// field language across the sheet — text input, custom dropdown trigger,
// and date popover trigger all share this container.
//
// `isInteractive` switches the inner content alignment so that menu/popover
// triggers expand to fill the row (so the whole pill is clickable when
// wrapped in a Button).

private struct FormField<Content: View>: View {
    let label: String
    var isInteractive: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
        }
    }
}

// MARK: - Preview

#Preview("NewTransactionView") {
    NewTransactionView(viewModel: .preview)
        .frame(width: 660, height: 720)
}

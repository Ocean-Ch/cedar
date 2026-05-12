import SwiftUI

// MARK: - NewTransactionView
// Presented as a .sheet modal. Single column, premium minimal layout
// inspired by the Wealthsimple input language: hero amount, bordered pill
// fields with floating labels above the value, native popovers for date
// and dropdowns. Receipt attachment is a compact inline pill at the bottom
// — kept available but no longer competing with the form for visual weight.

struct NewTransactionView: View {
    @State private var viewModel: NewTransactionViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showDatePopover = false
    @FocusState private var focusedField: FocusedField?

    private enum FocusedField: Hashable {
        case amount, payee, tag, memo
    }

    init(viewModel: NewTransactionViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    amountSection
                    essentialsSection
                    contextSection

                    Divider()
                        .overlay(Color.appOutlineVariant.opacity(0.4))
                        .padding(.vertical, AppSpacing.xs)

                    tagsSection
                    memoSection
                    receiptAttachRow

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(.appBody)
                            .foregroundStyle(Color.appError)
                    }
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
                        let filtered = newValue.filter { $0.isNumber || $0 == "." || $0 == "," }
                        if filtered != newValue { viewModel.amountText = filtered }
                    }
            }

            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.6))
                .frame(height: 1)
                .padding(.top, AppSpacing.xs)
        }
    }
}

// MARK: - Essentials (Payee + Category)

private extension NewTransactionView {
    var essentialsSection: some View {
        VStack(spacing: AppSpacing.md) {
            FormField(label: "Payee") {
                TextField("e.g. Hudson Coffee Roasters", text: $viewModel.merchant)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .payee)
            }

            FormField(label: "Category") {
                Menu {
                    Button("None") { viewModel.selectedCategoryId = nil }
                    Divider()
                    ForEach(viewModel.categories) { category in
                        Button {
                            viewModel.selectedCategoryId = category.id
                        } label: {
                            Label(category.name, systemImage: category.icon)
                        }
                    }
                } label: {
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
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
            }
        }
    }
}

// MARK: - Context (Date + Account)

private extension NewTransactionView {
    var contextSection: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            FormField(label: "Date") {
                Button {
                    showDatePopover.toggle()
                } label: {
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
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showDatePopover, arrowEdge: .bottom) {
                    datePopover
                }
            }

            FormField(label: "Account") {
                Menu {
                    ForEach(viewModel.accounts) { account in
                        Button(account.name) { viewModel.selectedAccountId = account.id }
                    }
                } label: {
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
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
            }
        }
    }

    var datePopover: some View {
        DatePicker("", selection: $viewModel.date, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .padding(AppSpacing.md)
            .frame(width: 320)
            .background(Color.appSurfaceContainerLowest)
    }
}

// MARK: - Tags

private extension NewTransactionView {
    var tagsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Tags")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            if !viewModel.selectedTags.isEmpty {
                HStack(spacing: AppSpacing.sm) {
                    ForEach(viewModel.selectedTags) { tag in
                        TagChip(label: tag.name, onRemove: {
                            viewModel.removeTag(tag.id)
                        })
                    }
                }
            }

            TextField("Add tag and press Return", text: $viewModel.tagInput)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: .tag)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm + 2)
                .overlay {
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
                }
                .onSubmit { viewModel.addTagByName() }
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
        HStack {
            Spacer()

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
    }
}

// MARK: - FormField
// Bordered pill with the label sitting on top and the control below. One
// field language across the sheet — text, menu, popover trigger all share
// this container.

private struct FormField<Content: View>: View {
    let label: String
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

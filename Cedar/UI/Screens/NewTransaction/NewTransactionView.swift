import SwiftUI

// MARK: - NewTransactionView
// Presented as a .sheet modal over the current screen.
// Layout:
//   Left column: form fields (amount, date, account, payee, category, tags, memo)
//   Right panel: receipt archive area

struct NewTransactionView: View {
    @State private var viewModel: NewTransactionViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: NewTransactionViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            formColumn
            Divider()
                .overlay(Color.appOutlineVariant.opacity(0.15))
            receiptPanel
        }
        .frame(minWidth: 1040, minHeight: 720)
        .background(Color.appSurface)
        .onAppear { viewModel.load() }
        .onChange(of: viewModel.didSave) { _, saved in
            if saved { dismiss() }
        }
    }
}

// MARK: - Form Column

private extension NewTransactionView {
    var formColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                sheetHeader
                amountSection
                formGrid
                tagsSection
                memoSection

                if let error = viewModel.errorMessage {
                    Text(error)
                        .font(.appBody)
                        .foregroundStyle(Color.appError)
                }
            }
            .padding(AppSpacing.xl)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Sheet Header

private extension NewTransactionView {
    var sheetHeader: some View {
        HStack(alignment: .top) {
            Text("Record Entry")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)

            Spacer()

            VStack(alignment: .trailing, spacing: AppSpacing.sm) {
                AppButton(label: "Save Transaction", variant: .primary, action: {
                    viewModel.save()
                })

                Text("\"Wealth consists not in having great possessions, but in having few wants.\" — Epictetus")
                    .font(.appBody)
                    .italic()
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 280)
            }
        }
    }
}

// MARK: - Helpers

private extension NewTransactionView {
    func requiredLabel(_ title: String) -> some View {
        HStack(spacing: 2) {
            Text(title)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            Text("*")
                .font(.appLabel)
                .foregroundStyle(Color.appError)
        }
    }
}

// MARK: - Amount Section

private extension NewTransactionView {
    var amountSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            requiredLabel("Transaction Amount")

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                Text("$")
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.4))

                TextField("0.00", text: $viewModel.amountText)
                    .font(.appDisplayLg)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
                    .onChange(of: viewModel.amountText) { _, newValue in
                        let filtered = newValue.filter { $0.isNumber || $0 == "." || $0 == "," }
                        if filtered != newValue { viewModel.amountText = filtered }
                    }
            }

            Rectangle()
                .fill(Color.appOutlineVariant)
                .frame(height: 1)
        }
    }
}

// MARK: - Form Grid

private extension NewTransactionView {
    var formGrid: some View {
        VStack(spacing: AppSpacing.xl) {
            // Row 1: Date of Record | Source Account
            HStack(alignment: .top, spacing: AppSpacing.xl) {
                // Date
                VStack(alignment: .leading, spacing: 0) {
                    Text("Date of Record")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                    DatePicker("", selection: $viewModel.date, displayedComponents: .date)
                        .labelsHidden()
                        .padding(.vertical, AppSpacing.md)
                    Rectangle()
                        .fill(Color.appOutlineVariant)
                        .frame(height: 1)
                }
                .frame(maxWidth: .infinity)

                // Source Account
                VStack(alignment: .leading, spacing: 0) {
                    requiredLabel("Source Account")
                    Menu {
                        ForEach(viewModel.accounts) { account in
                            Button(account.name) { viewModel.selectedAccountId = account.id }
                        }
                    } label: {
                        HStack {
                            Text(viewModel.selectedAccount?.name ?? "Select Account")
                                .font(.appBody)
                                .foregroundStyle(
                                    viewModel.selectedAccount != nil
                                        ? Color.appOnSurface
                                        : Color.appOnSurfaceVariant.opacity(0.5)
                                )
                            Spacer()
                            Image(systemName: "chevron.down")
                                .imageScale(.small)
                                .fontWeight(.thin)
                                .foregroundStyle(Color.appOnSurfaceVariant)
                        }
                        .padding(.vertical, AppSpacing.md)
                    }
                    Rectangle()
                        .fill(Color.appOutlineVariant)
                        .frame(height: 1)
                }
                .frame(maxWidth: .infinity)
            }

            // Row 2: Payee / Entity | Category
            HStack(alignment: .top, spacing: AppSpacing.xl) {
                // Payee
                VStack(alignment: .leading, spacing: 0) {
                    requiredLabel("Payee / Entity")
                    AppTextField(placeholder: "e.g. Hudson Coffee Roasters", text: $viewModel.merchant)
                }
                .frame(maxWidth: .infinity)

                // Category
                VStack(alignment: .leading, spacing: 0) {
                    Text("Category")
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                    Menu {
                        Button("None") { viewModel.selectedCategoryId = nil }
                        ForEach(viewModel.categories) { category in
                            Button {
                                viewModel.selectedCategoryId = category.id
                            } label: {
                                Label(category.name, systemImage: category.icon)
                            }
                        }
                    } label: {
                        HStack {
                            if let cat = viewModel.selectedCategory {
                                Image(systemName: cat.icon)
                                    .imageScale(.small)
                                    .fontWeight(.thin)
                                    .foregroundStyle(Color(hex: cat.color))
                                Text(cat.name)
                                    .font(.appBody)
                                    .foregroundStyle(Color.appOnSurface)
                            } else {
                                Text("Select Category")
                                    .font(.appBody)
                                    .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
                            }
                            Spacer()
                            Image(systemName: "chevron.down")
                                .imageScale(.small)
                                .fontWeight(.thin)
                                .foregroundStyle(Color.appOnSurfaceVariant)
                        }
                        .padding(.vertical, AppSpacing.md)
                    }
                    Rectangle()
                        .fill(Color.appOutlineVariant)
                        .frame(height: 1)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Tags Section

private extension NewTransactionView {
    var tagsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Identifiers (Tags)")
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

            HStack {
                TextField("Add tag and press Return...", text: $viewModel.tagInput)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
                    .onSubmit { viewModel.addTagByName() }
            }
            .padding(.vertical, AppSpacing.sm)

            Rectangle()
                .fill(Color.appOutlineVariant)
                .frame(height: 1)
        }
    }
}

// MARK: - Memo Section

private extension NewTransactionView {
    var memoSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Reflections / Memo")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            AppTextField(
                placeholder: "Add a personal note about this allocation...",
                text: $viewModel.memo,
                isMultiline: true
            )
        }
    }
}

// MARK: - Receipt Panel

private extension NewTransactionView {
    var receiptPanel: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            Text("Digital Proof")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            receiptDropArea
                .frame(maxHeight: .infinity)
        }
        .padding(AppSpacing.xl)
        .frame(width: 380)
    }

    var receiptDropArea: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 32))
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.4))

            Text("Archive Receipt")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            Text("Drag and drop scan or click to browse local files")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.xl)
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .stroke(
                    Color.appOutlineVariant.opacity(0.3),
                    style: StrokeStyle(lineWidth: 1, dash: [6, 4])
                )
        }
    }
}

// MARK: - Preview

#Preview("NewTransactionView") {
    NewTransactionView(viewModel: .preview)
        .frame(width: 780, height: 620)
}

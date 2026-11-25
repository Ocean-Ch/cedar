import SwiftUI

// MARK: - NewTransactionView
// Presented as a .sheet modal. Single column, premium minimal layout
// inspired by the Wealthsimple input language: hero amount, bordered pill
// fields with floating labels above the value, in-house dropdowns and
// calendar popovers (no native macOS Menu / .graphical DatePicker). Receipt
// attachment is a compact inline pill at the bottom.
//
// Chrome (header, footer, sizing, dismiss-on-save) is delegated to FormSheet.

struct NewTransactionView: View {
    @State private var viewModel: NewTransactionViewModel

    @State private var showDatePopover = false
    @State private var showEndDatePopover = false
    @FocusState private var focusedField: FocusedField?

    private enum FocusedField: Hashable {
        case payee, memo
    }

    init(viewModel: NewTransactionViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        FormSheet(
            title: viewModel.headerTitle,
            size: .tall,
            isSaving: viewModel.isSaving,
            errorMessage: viewModel.errorMessage,
            primaryLabel: viewModel.saveButtonLabel,
            primaryAction: { viewModel.save() },
            didSave: viewModel.didSave
        ) {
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
        }
        .tint(Color.appPrimary)
        .onAppear { viewModel.load() }
    }
}

// MARK: - Sheet size

extension View {
    /// The transaction editor's sheet size, shared by every screen that
    /// presents it. Roomy by default, but its floor sits well inside the
    /// window's own (920pt) — a sheet wider than its window is clipped on
    /// the left, which the old 1040pt minimum did at the default size.
    func transactionSheetFrame() -> some View {
        frame(minWidth: 620, idealWidth: 860, minHeight: 640, idealHeight: 780)
    }
}

// MARK: - Kind toggle (Expense / Income)

private extension NewTransactionView {
    var kindToggleSection: some View {
        SegmentedPillPicker<Bool>(
            segments: [
                .init(label: "Expense", value: true),
                .init(label: "Income",  value: false),
            ],
            selection: $viewModel.isExpense
        )
        .frame(maxWidth: 240, alignment: .leading)
    }
}

// MARK: - Amount (hero)

private extension NewTransactionView {
    var amountSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Transaction Amount")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HStack(alignment: .center, spacing: AppSpacing.md) {
                HeroAmountField(mode: .editable(text: $viewModel.amountText))
                // Entry denomination — defaults to the account's currency;
                // picking another converts on save (rate hint below).
                InlineDropdownPicker(
                    items: AppPreferences.supportedCurrencies.map(\.code),
                    selection: Binding(
                        get: { viewModel.effectiveCurrency },
                        set: { viewModel.setEnteredCurrency($0) }
                    ),
                    id: \.self,
                    display: { $0 },
                    secondary: { AppPreferences.currencyName(for: $0) },
                    panelWidth: 240
                )
            }

            if let preview = viewModel.conversionPreview {
                Text(preview)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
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
        SearchableSinglePicker(
            items: viewModel.filteredCategories,
            selectedId: $viewModel.selectedCategoryId,
            id: \.id,
            label: "Category",
            placeholder: "Select Category",
            name: \.name,
            icon: { (systemName: $0.icon, color: Color.from(categoryColor: $0.color)) },
            includeNone: true
        )
    }
}

// MARK: - Context (Date + Account)

private extension NewTransactionView {
    var contextSection: some View {
        // Side by side on the desktop modal; stacked on the phone, where
        // half a sheet can't hold a full date beside an account name.
        #if os(iOS)
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            dateField
            accountDropdown
        }
        #else
        HStack(alignment: .top, spacing: AppSpacing.md) {
            dateField
            accountDropdown
        }
        #endif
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
                #if os(iOS)
                .padding(AppSpacing.md)
                .presentationCompactAdaptation(.popover)
                #endif
        }
    }

    var accountDropdown: some View {
        SearchableSinglePicker(
            items: viewModel.accounts,
            selectedId: $viewModel.selectedAccountId,
            id: \.id,
            label: "Account",
            placeholder: "Select Account",
            name: \.name
        )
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
        SegmentedPillPicker<RecurrenceFrequency>(
            segments: RecurrenceFrequency.allCases.map {
                .init(label: $0.label, value: $0)
            },
            selection: $viewModel.frequency
        )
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
        SearchableMultiPicker(
            items: viewModel.tags,
            selectedIds: $viewModel.selectedTagIds,
            label: "Tags",
            placeholder: viewModel.tags.isEmpty ? "No tags yet" : "Select tags",
            name: \.name,
            emptyItemsMessage: "No tags yet — create one on the Categories screen."
        )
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

// MARK: - Preview

#Preview("NewTransactionView") {
    NewTransactionView(viewModel: .preview)
        .frame(width: 660, height: 720)
}

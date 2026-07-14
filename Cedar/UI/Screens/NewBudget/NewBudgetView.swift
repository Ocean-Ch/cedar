import SwiftUI

// MARK: - NewBudgetView
// Presented as a .sheet modal from the Budgets screen. Same form vocabulary
// as the other modal sheets: FormSheet chrome, FormField for date triggers,
// SearchableSinglePicker for category, SegmentedPillPicker for period /
// alert threshold / rollover, HeroAmountField for the budget amount.
//
// Edit mode locks the category and the date boundaries (UpdateBudgetUseCase
// does not accept them); a small caption surfaces them read-only so the
// user still sees the budget's full shape. The footer carries a destructive
// "Delete Budget" slot in edit mode.

struct NewBudgetView: View {
    @State private var viewModel: NewBudgetViewModel

    @State private var showStartDatePopover = false
    @State private var showEndDatePopover = false

    init(viewModel: NewBudgetViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        FormSheet(
            title: viewModel.headerTitle,
            size: .standard,
            isSaving: viewModel.isSaving || viewModel.isDeleting,
            errorMessage: viewModel.errorMessage,
            primaryLabel: viewModel.saveButtonLabel,
            primaryAction: { viewModel.save() },
            destructive: viewModel.isEditing
                ? .init(label: "Delete Budget", action: { viewModel.delete() })
                : nil,
            didSave: viewModel.didSave
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                categorySection
                amountSection
                periodSection
                if viewModel.isEditing {
                    boundaryCaption
                } else if viewModel.period == .custom {
                    customDatesSection
                } else {
                    startDateSection
                }
                alertSection
                rolloverSection
            }
        }
        .tint(Color.appPrimary)
        .onAppear { viewModel.load() }
    }
}

// MARK: - Category

private extension NewBudgetView {
    @ViewBuilder
    var categorySection: some View {
        if viewModel.isEditing, let selected = viewModel.categories.first(where: { $0.id == viewModel.selectedCategoryId }) {
            FormField(label: "Category") {
                HStack(spacing: AppSpacing.sm) {
                    Image(systemName: selected.icon)
                        .imageScale(.small)
                        .foregroundStyle(Color.from(categoryColor: selected.color))
                    Text(selected.name)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                }
            }
        } else {
            SearchableSinglePicker<Category, UUID>(
                items: viewModel.availableCategories,
                selectedId: $viewModel.selectedCategoryId,
                id: \.id,
                label: "Category",
                placeholder: "Select Category",
                name: \.name,
                icon: { ($0.icon, Color.from(categoryColor: $0.color)) }
            )
        }
    }
}

// MARK: - Amount

private extension NewBudgetView {
    var amountSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Budget Amount")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            HeroAmountField(mode: .editable(text: $viewModel.amountText))

            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.6))
                .frame(height: 1)
                .padding(.top, AppSpacing.xs)
        }
    }
}

// MARK: - Period

private extension NewBudgetView {
    var periodSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Period")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            SegmentedPillPicker<BudgetPeriod>(
                segments: [
                    .init(label: "Weekly",  value: .weekly),
                    .init(label: "Monthly", value: .monthly),
                    .init(label: "Custom",  value: .custom),
                ],
                selection: $viewModel.period
            )
            .frame(maxWidth: 360, alignment: .leading)
        }
    }
}

// MARK: - Dates

private extension NewBudgetView {
    var startDateSection: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            startDateField
            Spacer()
        }
    }

    var customDatesSection: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            startDateField
            endDateField
        }
    }

    var startDateField: some View {
        Button {
            showStartDatePopover.toggle()
        } label: {
            FormField(label: "Start Date", isInteractive: true) {
                dateRow(text: viewModel.startDate.formatted(.dateTime.month(.wide).day().year()))
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showStartDatePopover, arrowEdge: .bottom) {
            AppCalendar(selection: $viewModel.startDate)
        }
    }

    var endDateField: some View {
        Button {
            showEndDatePopover.toggle()
        } label: {
            FormField(label: "End Date", isInteractive: true) {
                dateRow(text: viewModel.endDate.formatted(.dateTime.month(.wide).day().year()))
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showEndDatePopover, arrowEdge: .bottom) {
            AppCalendar(selection: $viewModel.endDate)
        }
    }

    func dateRow(text: String) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Text(text)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
            Spacer(minLength: 0)
            Image(systemName: "calendar")
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }

    /// Edit-mode read-only echo of the budget's date boundaries — the update
    /// use case doesn't accept startDate / endDate, so we don't render
    /// pickers for them. The caption keeps the user oriented.
    var boundaryCaption: some View {
        HStack(spacing: AppSpacing.xs) {
            Image(systemName: "calendar")
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant)
            Text(boundaryCaptionText)
                .font(.appBody)
                .italic()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.85))
        }
    }

    var boundaryCaptionText: String {
        let start = viewModel.startDate.formatted(.dateTime.month(.abbreviated).day().year())
        if viewModel.period == .custom {
            let end = viewModel.endDate.formatted(.dateTime.month(.abbreviated).day().year())
            return "Started \(start) · Ends \(end)"
        }
        return "Started \(start)"
    }
}

// MARK: - Alert threshold

private extension NewBudgetView {
    var alertSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Alert At")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            SegmentedPillPicker<Int>(
                segments: NewBudgetViewModel.alertOptions.map {
                    .init(label: "\($0)%", value: $0)
                },
                selection: $viewModel.alertPercent
            )
            .frame(maxWidth: 360, alignment: .leading)
        }
    }
}

// MARK: - Rollover

private extension NewBudgetView {
    var rolloverSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Roll Over Unspent")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            SegmentedPillPicker<Bool>(
                segments: [
                    .init(label: "Off", value: false),
                    .init(label: "On",  value: true),
                ],
                selection: $viewModel.rollover
            )
            .frame(maxWidth: 240, alignment: .leading)
        }
    }
}

// MARK: - Preview

#Preview("NewBudgetView") {
    NewBudgetView(viewModel: .preview)
        .frame(width: 700, height: 720)
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

import SwiftUI

// MARK: - NewCategoryView
// Presented as a .sheet modal from the Categories screen.

struct NewCategoryView: View {
    @State private var viewModel: NewCategoryViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: NewCategoryViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            content
            footerActions
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 480, idealHeight: 520)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .onChange(of: viewModel.didSave) { _, didSave in
            if didSave { dismiss() }
        }
    }
}

// MARK: - Content

private extension NewCategoryView {
    var content: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            HStack(alignment: .top) {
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
                }
                .buttonStyle(.plain)
            }

            nameField
            kindPicker
            colorPicker
            iconPicker

            if let error = viewModel.errorMessage {
                Text(error)
                    .font(.appBody)
                    .foregroundStyle(Color.appError)
            }
        }
        .padding(AppSpacing.xl)
    }

    var nameField: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Name")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            TextField("e.g. Subscriptions", text: $viewModel.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .textFieldStyle(.plain)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm + 2)
                .overlay {
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
                }
        }
    }

    var kindPicker: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Kind")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HStack(spacing: 0) {
                kindButton(label: "Expense", kind: .expense)
                kindButton(label: "Income",  kind: .income)
            }
            .padding(3)
            .background(Color.appSurfaceContainerLow)
            .clipShape(Capsule())
            .frame(maxWidth: 240, alignment: .leading)
        }
    }

    func kindButton(label: String, kind: CategoryKind) -> some View {
        let isSelected = viewModel.selectedKind == kind
        return Button {
            viewModel.selectedKind = kind
        } label: {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(isSelected ? Color.appOnPrimary : Color.appOnSurfaceVariant)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.xs + 1)
                .background(Capsule().fill(isSelected ? Color.appPrimary : Color.clear))
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
    }

    var colorPicker: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Color")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            let columns = Array(repeating: GridItem(.fixed(28), spacing: AppSpacing.xs), count: 7)
            LazyVGrid(columns: columns, spacing: AppSpacing.xs) {
                ForEach(NewCategoryViewModel.availableColors, id: \.value) { item in
                    let color = Color.from(categoryColor: item.value)
                    let isSelected = viewModel.selectedColor == item.value
                    Circle()
                        .fill(color)
                        .frame(width: 24, height: 24)
                        .overlay {
                            if isSelected {
                                Circle()
                                    .strokeBorder(Color.appOnSurface, lineWidth: 2)
                                    .padding(-3)
                            }
                        }
                        .onTapGesture { viewModel.selectedColor = item.value }
                }
            }
        }
    }

    var iconPicker: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Icon")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            let columns = Array(repeating: GridItem(.fixed(40), spacing: AppSpacing.xs), count: 10)
            LazyVGrid(columns: columns, spacing: AppSpacing.xs) {
                ForEach(NewCategoryViewModel.availableIcons, id: \.self) { icon in
                    let isSelected = viewModel.selectedIcon == icon
                    ZStack {
                        RoundedRectangle(cornerRadius: AppRadius.default)
                            .fill(isSelected
                                  ? Color.from(categoryColor: viewModel.selectedColor).opacity(0.15)
                                  : Color.appSurfaceContainerLow)
                            .frame(width: 36, height: 36)
                        Image(systemName: icon)
                            .imageScale(.small)
                            .fontWeight(.thin)
                            .foregroundStyle(isSelected
                                             ? Color.from(categoryColor: viewModel.selectedColor)
                                             : Color.appOnSurfaceVariant)
                    }
                    .onTapGesture { viewModel.selectedIcon = icon }
                }
            }
        }
    }
}

// MARK: - Footer actions

private extension NewCategoryView {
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
                label: viewModel.saveButtonLabel,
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

// MARK: - Preview

#Preview("NewCategoryView") {
    NewCategoryView(viewModel: .preview)
        .frame(width: 600, height: 560)
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

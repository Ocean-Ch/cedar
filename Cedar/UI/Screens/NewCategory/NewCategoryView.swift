import SwiftUI

// MARK: - NewCategoryView
// Presented as a .sheet modal from the Categories screen. Chrome is
// delegated to FormSheet; the body uses FormField for the name input and
// SegmentedPillPicker for the kind toggle. The color swatches and icon
// grid stay bespoke because they ARE the value — wrapping them in a
// FormField pill would be backwards.

struct NewCategoryView: View {
    @State private var viewModel: NewCategoryViewModel

    init(viewModel: NewCategoryViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        FormSheet(
            title: viewModel.headerTitle,
            size: .compact,
            isSaving: viewModel.isSaving,
            errorMessage: viewModel.errorMessage,
            primaryLabel: viewModel.saveButtonLabel,
            primaryAction: { viewModel.save() },
            didSave: viewModel.didSave,
            startsFocused: !viewModel.isEditing
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                nameField
                kindPicker
                colorPicker
                iconPicker
            }
        }
        .tint(Color.appPrimary)
    }
}

// MARK: - Fields

private extension NewCategoryView {
    var nameField: some View {
        FormField(label: "Name") {
            TextField("e.g. Subscriptions", text: $viewModel.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .textFieldStyle(.plain)
        }
    }

    var kindPicker: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Kind")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            SegmentedPillPicker<CategoryKind>(
                segments: [
                    .init(label: "Expense", value: .expense),
                    .init(label: "Income",  value: .income),
                ],
                selection: $viewModel.selectedKind
            )
            .frame(maxWidth: 240, alignment: .leading)
        }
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

// MARK: - Preview

#Preview("NewCategoryView") {
    NewCategoryView(viewModel: .preview)
        .frame(width: 600, height: 560)
        .padding(AppSpacing.xl)
        .background(Color.appSurface)
}

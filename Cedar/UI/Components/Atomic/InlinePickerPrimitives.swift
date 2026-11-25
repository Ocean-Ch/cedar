import SwiftUI

// MARK: - InlinePickerPrimitives
// Small building blocks shared by SearchableSinglePicker and
// SearchableMultiPicker. Keeping them here lets the two pickers stay
// concrete (no shared base class) while still presenting one visual
// language: same chevron, same row hover, same search bar, same empty
// state copy slot.

// MARK: PickerChevron
// Thin chevron used on every field-anchored picker trigger. Replaces the
// heavier `.imageScale(.small) + .fontWeight(.thin)` combo with an explicit
// 10pt / .medium pairing — visually lighter at the same optical size and
// avoids the cartoonish look of the default macOS Menu indicator.

struct PickerChevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Color.appOnSurfaceVariant)
            .rotationEffect(.degrees(isOpen ? 180 : 0))
            .animation(.easeInOut(duration: 0.18), value: isOpen)
    }
}

// MARK: PickerSearchRow
// Magnifier + plain TextField + clearable x. Submitting selects whatever
// the caller decides — usually "the first match".

struct PickerSearchRow: View {
    @Binding var query: String
    var focused: FocusState<Bool>.Binding
    var placeholder: String = "Search"
    var onSubmit: () -> Void

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.appOnSurfaceVariant)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .focused(focused)
                .onSubmit(onSubmit)
            if !query.isEmpty {
                Button {
                    query = ""
                    focused.wrappedValue = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm + 2)
        // A plain TextField takes any height it's offered; in a re-flowing
        // row (`ViewThatFits`) that stretched the pill to ~48pt with the
        // placeholder floating above its icon. One line, always.
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: PickerRow
// Hoverable, selectable row. Checkmark on the trailing edge for selected
// items — single- and multi-select pickers share this row so they read as
// one component family.

struct PickerRow<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.sm) {
                content()
                Spacer(minLength: AppSpacing.sm)
                if isSelected {
                    Image(systemName: "checkmark")
                        .imageScale(.small)
                        .fontWeight(.thin)
                        .foregroundStyle(Color.appPrimary)
                }
            }
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, AppSpacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.lg)
                    .fill(isHovered ? Color.appSurfaceContainerLow : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: PickerEmptyState

struct PickerEmptyState: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

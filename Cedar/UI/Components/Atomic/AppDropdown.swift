import SwiftUI

// MARK: - AppDropdown
// In-house dropdown that wraps a click target in a popover styled with our
// own typography and spacing tokens — replaces the native macOS Menu when
// we want full visual control over the open state and row layout.
//
// The trigger is provided by the caller (so it can match whatever field
// language surrounds it) and the popover renders a scrollable column of
// rows. Click-outside dismissal is handled by SwiftUI's popover.

struct AppDropdown<Trigger: View, Content: View>: View {
    @Binding var isOpen: Bool
    var minWidth: CGFloat = 240
    var maxHeight: CGFloat = 320
    @ViewBuilder let trigger: () -> Trigger
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            trigger()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    content()
                }
                .padding(AppSpacing.xs)
            }
            .frame(minWidth: minWidth, maxHeight: maxHeight)
            .background(Color.appSurfaceContainerLowest)
        }
    }
}

// MARK: - AppDropdownRow
// One row inside an AppDropdown popover. Hover paints a soft surface tint;
// the selected row carries a primary-coloured checkmark on the trailing edge.

struct AppDropdownRow<Content: View>: View {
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
            .padding(.horizontal, AppSpacing.md)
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

// MARK: - Preview

#Preview("AppDropdown") {
    struct Demo: View {
        @State private var open = false
        @State private var selected = "Premier Checking"
        let options = ["Premier Checking", "High-Yield Reserve", "Brokerage", "Travel Card"]

        var body: some View {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                AppDropdown(isOpen: $open) {
                    HStack {
                        Text(selected)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .imageScale(.small)
                            .fontWeight(.thin)
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                    .padding(AppSpacing.md)
                    .overlay {
                        RoundedRectangle(cornerRadius: AppRadius.lg)
                            .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
                    }
                } content: {
                    ForEach(options, id: \.self) { option in
                        AppDropdownRow(
                            isSelected: option == selected,
                            action: { selected = option; open = false }
                        ) {
                            Text(option)
                                .font(.appBody)
                                .foregroundStyle(Color.appOnSurface)
                        }
                    }
                }
                .frame(width: 280)
            }
            .padding(AppSpacing.xl)
            .frame(width: 400, height: 300, alignment: .topLeading)
            .background(Color.appSurface)
        }
    }
    return Demo()
}

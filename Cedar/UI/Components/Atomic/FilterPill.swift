import SwiftUI

// MARK: - FilterPill
// Date/category/tag filter controls above the transaction list.
// Inactive: ghost style with outlineVariant border at 20% opacity.
// Active: surfaceContainerHigh fill.

struct FilterPill: View {
    let label: String
    var isActive: Bool = false
    /// Dropdown pills (date/category/tag) show a chevron; plain toggle pills
    /// (e.g. the Needs Review filter) suppress it.
    var showsChevron: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            FilterPillLabel(label: label, isActive: isActive, showsChevron: showsChevron)
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

// MARK: - FilterPillMenu
// Same pill visual, but tapping opens a dropdown menu instead of firing an
// action — the date/category/tag pickers above the transaction list.

struct FilterPillMenu<Content: View>: View {
    let label: String
    var isActive: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            FilterPillLabel(label: label, isActive: isActive, showsChevron: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - Shared pill label

private struct FilterPillLabel: View {
    let label: String
    let isActive: Bool
    let showsChevron: Bool

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            Text(label)
                .appLabelStyle()
                .lineLimit(1)
                .foregroundStyle(
                    isActive ? Color.appOnSurface : Color.appOnSurfaceVariant
                )

            if showsChevron {
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(
                        isActive ? Color.appOnSurface : Color.appOnSurfaceVariant.opacity(0.7)
                    )
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(isActive ? Color.appSurfaceContainerHigh : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.full))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.full)
                .stroke(
                    isActive ? Color.clear : Color.appOutlineVariant.opacity(0.2),
                    lineWidth: 1
                )
        }
    }
}

// MARK: - Preview

#Preview("FilterPill") {
    HStack(spacing: AppSpacing.sm) {
        FilterPill(label: "All Dates", isActive: false, action: {})
        FilterPill(label: "Category", isActive: true, action: {})
        FilterPill(label: "Tags", isActive: false, action: {})
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

import SwiftUI

// MARK: - PillButton
// Unified action-pill used across the app. Two roles:
//   • `.primary`   — solid forest green, mixed-case body type. Reserved for
//                    the one global CTA in the app chrome (toolbar New
//                    Transaction). Statement, not control.
//   • `.secondary` — outlined terracotta pill, uppercase label type. Used
//                    for both "+ Add X" affordances inside populated
//                    surfaces and (at `.large`) for empty-state CTAs. Same
//                    silhouette either way — the empty-state version simply
//                    breathes more so it anchors a barren canvas without
//                    competing with the global green primary above it.
//
// Both share the same Capsule shape so the button vocabulary feels of a
// piece — visual weight (fill vs. outline) carries the hierarchy, not the
// silhouette.

enum PillButtonStyle {
    case primary
    case secondary
    case destructive
}

enum PillButtonSize {
    case regular
    case large
}

struct PillButton: View {
    let icon: String?
    let label: String
    let style: PillButtonStyle
    let size: PillButtonSize
    let action: () -> Void

    init(
        icon: String? = "plus",
        label: String,
        style: PillButtonStyle,
        size: PillButtonSize = .regular,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.label = label
        self.style = style
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.xs) {
                if let icon {
                    Image(systemName: icon)
                        .imageScale(.small)
                        .fontWeight(.thin)
                }
                labelText
                    .lineLimit(1)
            }
            // A pill is all-or-nothing: refuse compression rather than wrap
            // the label letter-by-letter into a tall oval. Parents must give
            // it room (stack rows on narrow canvases), not squeeze it.
            .fixedSize()
            .foregroundStyle(foreground)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(Capsule().fill(backgroundFill))
            .overlay(borderOverlay)
            // Flattens layers so the toolbar / surface material does not
            // fringe along the pill edge — same trick the legacy toolbar
            // button used.
            .compositingGroup()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Typography

    @ViewBuilder
    private var labelText: some View {
        switch style {
        case .primary:
            Text(label).font(.appBody)
        case .secondary, .destructive:
            Text(label).appLabelStyle()
        }
    }

    // MARK: - Color

    private var foreground: Color {
        switch style {
        case .primary:     return Color.appOnPrimary
        case .secondary:   return Color.appSecondary
        case .destructive: return Color.appError
        }
    }

    private var backgroundFill: Color {
        switch style {
        case .primary:                 return Color.appPrimary
        case .secondary, .destructive: return Color.clear
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        switch style {
        case .primary:
            EmptyView()
        case .secondary:
            Capsule().stroke(Color.appSecondary.opacity(0.7), lineWidth: 1)
        case .destructive:
            Capsule().stroke(Color.appError.opacity(0.7), lineWidth: 1)
        }
    }

    // MARK: - Sizing

    private var horizontalPadding: CGFloat {
        switch size {
        case .regular: return AppSpacing.md
        case .large:   return AppSpacing.lg
        }
    }

    private var verticalPadding: CGFloat {
        switch (style, size) {
        case (.primary, .regular):                     return AppSpacing.sm
        case (.primary, .large):                       return AppSpacing.sm + 2
        case (.secondary, .regular),
             (.destructive, .regular):                 return AppSpacing.xs + 2
        case (.secondary, .large),
             (.destructive, .large):                   return AppSpacing.sm
        }
    }
}

// MARK: - Preview

#Preview("PillButton") {
    VStack(alignment: .leading, spacing: AppSpacing.lg) {
        PillButton(label: "New Transaction", style: .primary, action: {})
        PillButton(label: "Add Account", style: .secondary, action: {})
        PillButton(label: "Add Category", style: .secondary, action: {})
        PillButton(icon: nil, label: "Set budget",
                   style: .secondary, size: .large, action: {})
        PillButton(icon: "trash", label: "Reset All Data",
                   style: .destructive, action: {})
    }
    .padding(AppSpacing.xl)
    .frame(width: 400)
    .background(Color.appSurface)
}

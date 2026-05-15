import SwiftUI

// MARK: - PillButton
// Unified action-pill used across the app. Two roles:
//   • `.primary`   — solid forest green, mixed-case body type. Reserved for the
//                    one screen-level CTA (toolbar New Transaction, empty-state
//                    heroes). Statement, not control.
//   • `.secondary` — outlined cream pill, uppercase label type. The "+ Add X"
//                    affordance that lives next to filter chips when the
//                    surface already has content. Reads as a control, not a
//                    hero.
//
// Both share the same Capsule shape so the button vocabulary feels of a
// piece across the app — the visual weight (solid vs. outlined, body vs.
// label type) is what carries the hierarchy, not the silhouette.
//
// Two sizes: `.regular` is the default; `.large` adds breathing room for
// empty-state heroes (e.g. "Set your first budget") that anchor an otherwise
// barren canvas.

enum PillButtonStyle {
    case primary
    case secondary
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
            }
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
        case .secondary:
            Text(label).appLabelStyle()
        }
    }

    // MARK: - Color

    private var foreground: Color {
        switch style {
        case .primary:   return Color.appOnPrimary
        case .secondary: return Color.appSecondary
        }
    }

    private var backgroundFill: Color {
        switch style {
        case .primary:   return Color.appPrimary
        case .secondary: return Color.clear
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        if style == .secondary {
            Capsule().stroke(Color.appSecondary.opacity(0.7), lineWidth: 1)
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
        case (.primary, .regular):    return AppSpacing.sm
        case (.primary, .large):      return AppSpacing.sm + 2
        case (.secondary, .regular):  return AppSpacing.xs + 2
        case (.secondary, .large):    return AppSpacing.sm
        }
    }
}

// MARK: - Preview

#Preview("PillButton") {
    VStack(alignment: .leading, spacing: AppSpacing.lg) {
        PillButton(label: "New Transaction", style: .primary, action: {})
        PillButton(icon: nil, label: "Set your first budget",
                   style: .primary, size: .large, action: {})
        PillButton(label: "Add Account", style: .secondary, action: {})
        PillButton(label: "Add Category", style: .secondary, action: {})
    }
    .padding(AppSpacing.xl)
    .frame(width: 400)
    .background(Color.appSurface)
}

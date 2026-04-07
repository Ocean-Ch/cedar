import SwiftUI

// MARK: - Button Variant

enum ButtonVariant {
    case primary
    case secondary
    case tertiary
}

// MARK: - AppButton

struct AppButton: View {
    let label: String
    let variant: ButtonVariant
    let action: () -> Void
    var isDestructive: Bool = false

    var body: some View {
        Button {
            action()
        } label: {
            Text(label)
                .font(.appBody)
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
                .overlay {
                    if variant == .secondary {
                        RoundedRectangle(cornerRadius: AppRadius.lg)
                            .stroke(Color.appOutlineVariant.opacity(0.2), lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Colors

    private var foregroundColor: Color {
        if isDestructive { return Color.appError }
        switch variant {
        case .primary:   return Color.appOnPrimary
        case .secondary: return Color.appOnSurface
        case .tertiary:  return Color.appOnSurface
        }
    }

    @ViewBuilder
    private var background: some View {
        switch variant {
        case .primary:
            if isDestructive {
                Color.appError
            } else {
                Color.appPrimaryGradient
            }
        case .secondary:
            Color.clear
        case .tertiary:
            isDestructive ? Color.appError.opacity(0.1) : Color.appSurfaceContainerHigh
        }
    }
}

// MARK: - Preview

#Preview("AppButton Variants") {
    VStack(spacing: AppSpacing.md) {
        AppButton(label: "Save Transaction", variant: .primary, action: {})
        AppButton(label: "Export CSV", variant: .secondary, action: {})
        AppButton(label: "Refine Strategy", variant: .tertiary, action: {})
        AppButton(label: "Delete Entry", variant: .primary, action: {}, isDestructive: true)
        AppButton(label: "Remove", variant: .tertiary, action: {}, isDestructive: true)
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

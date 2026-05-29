import SwiftUI

// MARK: - ThemeSwatch
// Single-card preview of a Theme in the Settings appearance section. Renders
// three palette dots (primary / surface / on-surface) on a `surfaceContainerLow`
// tile, with the theme name below. Active state is a 2pt ring in `appPrimary`.
//
// Reads from the supplied `theme` directly — not from `Theme.current` — so the
// swatch tile previews the *target* palette regardless of what's currently
// selected. That's what makes the picker readable.

struct ThemeSwatch: View {

    let theme: Theme
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                tile
                Text(theme.name)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
            }
            .padding(AppSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: AppRadius.xl)
                    .fill(Color.appSurfaceContainerLow)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.xl)
                    .stroke(isSelected ? Color.appPrimary : Color.clear, lineWidth: 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: AppRadius.lg)
            .fill(theme.surface)
            .frame(height: 64)
            .overlay {
                HStack(spacing: AppSpacing.sm) {
                    dot(theme.primary)
                    dot(theme.secondary)
                    dot(theme.onSurface)
                    Spacer()
                }
                .padding(.horizontal, AppSpacing.md)
            }
    }

    private func dot(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 18, height: 18)
            .overlay {
                Circle().stroke(Color.appOutlineVariant.opacity(0.4), lineWidth: 0.5)
            }
    }
}

// MARK: - Preview

#Preview("ThemeSwatch") {
    HStack(spacing: AppSpacing.md) {
        ThemeSwatch(theme: .forestFloor, isSelected: true, action: {})
        ThemeSwatch(theme: .libraryOak, isSelected: false, action: {})
        ThemeSwatch(theme: .cobaltVellum, isSelected: false, action: {})
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

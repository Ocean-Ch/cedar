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
    /// Phone size: the tile alone carries the selection ring, with the name
    /// under it — no surrounding card, so three fit across a 400pt screen.
    var compact: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if compact {
                compactBody
            } else {
                regularBody
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var compactBody: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs + 2) {
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .fill(theme.surface)
                .frame(height: 44)
                .overlay {
                    HStack(spacing: AppSpacing.xs) {
                        dot(theme.primary, size: 12)
                        dot(theme.secondary, size: 12)
                        dot(theme.onSurface, size: 12)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .stroke(isSelected ? Color.appPrimary : Color.appOutlineVariant.opacity(0.4),
                                lineWidth: isSelected ? 2 : 0.5)
                }
            Text(theme.name)
                .appCaptionStyle()
                .foregroundStyle(isSelected ? Color.appPrimary : Color.appOnSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var regularBody: some View {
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

    private func dot(_ color: Color, size: CGFloat = 18) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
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

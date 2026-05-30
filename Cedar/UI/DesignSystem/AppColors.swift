import SwiftUI

// MARK: - Color(hex:) initializer

extension Color {
    /// Resolves a category color string — either a named color (e.g. "indigo") or a hex value (e.g. "#173124").
    static func from(categoryColor string: String) -> Color {
        switch string.lowercased() {
        case "indigo":  return .indigo
        case "green":   return .green
        case "orange":  return .orange
        case "blue":    return .blue
        case "red":     return .red
        case "purple":  return .purple
        case "pink":    return .pink
        case "teal":    return .teal
        case "cyan":    return .cyan
        case "yellow":  return .yellow
        case "brown":   return .brown
        case "mint":    return .mint
        case "emerald": return Color(hex: "#50C878")
        case "gray":    return .gray
        default:        return Color(hex: string)
        }
    }

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch hex.count {
        case 6:
            (r, g, b, a) = (int >> 16, int >> 8 & 0xFF, int & 0xFF, 255)
        case 8:
            (r, g, b, a) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (0, 0, 0, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - Design System Color Tokens
// Source of truth: docs/design-philosophy.md §2 "The Forest Floor"
//
// Tokens resolve to the active palette via `Theme.current` — swap themes by
// mutating `Theme.current` (through `ThemeManager`) rather than editing the
// hex values here. Do not hardcode hex anywhere else in the codebase; if a
// screen needs a value the system doesn't have, add it as a Theme field
// across every palette so every theme stays whole.

extension Color {

    // MARK: Primary
    static var appPrimary:            Color { Theme.current.primary }
    static var appPrimaryContainer:   Color { Theme.current.primaryContainer }
    static var appPrimaryFixed:       Color { Theme.current.primaryFixed }
    static var appPrimaryFixedDim:    Color { Theme.current.primaryFixedDim }
    static var appOnPrimary:          Color { Theme.current.onPrimary }
    static var appOnPrimaryContainer: Color { Theme.current.onPrimaryContainer }

    // MARK: Secondary
    static var appSecondary:            Color { Theme.current.secondary }
    static var appSecondaryContainer:   Color { Theme.current.secondaryContainer }
    static var appOnSecondaryContainer: Color { Theme.current.onSecondaryContainer }

    // MARK: Tertiary
    static var appTertiary:          Color { Theme.current.tertiary }
    static var appTertiaryContainer: Color { Theme.current.tertiaryContainer }
    static var appTertiaryFixed:     Color { Theme.current.tertiaryFixed }
    static var appTertiaryFixedDim:  Color { Theme.current.tertiaryFixedDim }

    // MARK: Surface
    static var appSurface:                 Color { Theme.current.surface }
    static var appSurfaceBright:           Color { Theme.current.surfaceBright }
    static var appSurfaceContainerLowest:  Color { Theme.current.surfaceContainerLowest }
    static var appSurfaceContainerLow:     Color { Theme.current.surfaceContainerLow }
    static var appSurfaceContainer:        Color { Theme.current.surfaceContainer }
    static var appSurfaceContainerHigh:    Color { Theme.current.surfaceContainerHigh }
    static var appSurfaceContainerHighest: Color { Theme.current.surfaceContainerHighest }
    static var appSurfaceDim:              Color { Theme.current.surfaceDim }

    // MARK: Content
    static var appOnSurface:        Color { Theme.current.onSurface }
    static var appOnSurfaceVariant: Color { Theme.current.onSurfaceVariant }
    static var appOnBackground:     Color { Theme.current.onBackground }

    // MARK: Outline
    static var appOutline:        Color { Theme.current.outline }
    static var appOutlineVariant: Color { Theme.current.outlineVariant }

    // MARK: Semantic
    static var appError:          Color { Theme.current.error }
    static var appWarning:        Color { Theme.current.warning }
    static var appInverseSurface: Color { Theme.current.inverseSurface }
}

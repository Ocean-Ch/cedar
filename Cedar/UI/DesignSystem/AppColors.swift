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
// Do not hardcode hex values anywhere else in the codebase.

extension Color {

    // MARK: Primary — Forest Green
    static let appPrimary            = Color(hex: "#173124")
    static let appPrimaryContainer   = Color(hex: "#2d4739")
    static let appPrimaryFixed       = Color(hex: "#ccead6")
    static let appPrimaryFixedDim    = Color(hex: "#b0cdbb")
    static let appOnPrimary          = Color(hex: "#ffffff")
    static let appOnPrimaryContainer = Color(hex: "#98b5a3")

    // MARK: Secondary — Warm Terracotta
    static let appSecondary              = Color(hex: "#77574d")
    static let appSecondaryContainer     = Color(hex: "#fed3c7")
    static let appOnSecondaryContainer   = Color(hex: "#795950")

    // MARK: Tertiary — Deep Forest
    static let appTertiary           = Color(hex: "#1f3025")
    static let appTertiaryContainer  = Color(hex: "#34463a")
    static let appTertiaryFixed      = Color(hex: "#d3e8d7")

    // MARK: Surface — Warm Parchment
    static let appSurface                    = Color(hex: "#fcf9f4")
    static let appSurfaceBright              = Color(hex: "#fcf9f4")
    static let appSurfaceContainerLowest     = Color(hex: "#ffffff")
    static let appSurfaceContainerLow        = Color(hex: "#f6f3ee")
    static let appSurfaceContainer           = Color(hex: "#f0ede8")
    static let appSurfaceContainerHigh       = Color(hex: "#ebe8e3")
    static let appSurfaceContainerHighest    = Color(hex: "#e5e2dd")
    static let appSurfaceDim                 = Color(hex: "#dcdad5")

    // MARK: Content
    static let appOnSurface         = Color(hex: "#1c1c19")
    static let appOnSurfaceVariant  = Color(hex: "#424844")
    static let appOnBackground      = Color(hex: "#1c1c19")

    // MARK: Outline
    static let appOutline        = Color(hex: "#727973")
    static let appOutlineVariant = Color(hex: "#c2c8c2")

    // MARK: Semantic
    static let appError          = Color(hex: "#ba1a1a")
    static let appInverseSurface = Color(hex: "#31302d")

    // MARK: Tapered branch divider color (docs/design-philosophy.md §5)
    static let appTertiaryFixedDim = Color(hex: "#b7cbbc")

    // MARK: Warning — amber, used by BudgetProgressBar (80–99% spend)
    static let appWarning = Color(hex: "#a07820")

    // MARK: Primary CTA Gradient
    // 15° linear gradient from primary to on-primary-container — the signature brand moment.
    static var appPrimaryGradient: LinearGradient {
        LinearGradient(
            colors: [.appPrimary, .appOnPrimaryContainer],
            startPoint: UnitPoint(x: 0.13, y: 0),   // ~15°
            endPoint:   UnitPoint(x: 0.87, y: 1)
        )
    }
}

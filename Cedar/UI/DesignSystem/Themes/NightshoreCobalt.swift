import SwiftUI

// MARK: - Nightshore Cobalt
// Dark counterpart to Cobalt Vellum. Cool slate surfaces with a pale
// cobalt primary — quiet, architectural, late.

extension Theme {
    static let nightshoreCobalt = Theme(
        id: "nightshore-cobalt",
        name: "Nightshore Cobalt",
        colorScheme: .dark,

        primary:            Color(hex: "#a8c3e0"),
        primaryContainer:   Color(hex: "#2c4664"),
        primaryFixed:       Color(hex: "#1a3050"),
        primaryFixedDim:    Color(hex: "#3a5474"),
        onPrimary:          Color(hex: "#0a131e"),
        onPrimaryContainer: Color(hex: "#c4d7ec"),

        secondary:            Color(hex: "#b6c2d2"),
        secondaryContainer:   Color(hex: "#3e4b5d"),
        onSecondaryContainer: Color(hex: "#d4dde9"),

        tertiary:          Color(hex: "#a4b5c8"),
        tertiaryContainer: Color(hex: "#39455a"),
        tertiaryFixed:     Color(hex: "#26303f"),
        tertiaryFixedDim:  Color(hex: "#495669"),

        surface:                 Color(hex: "#13161b"),
        surfaceBright:           Color(hex: "#1c2026"),
        surfaceContainerLowest:  Color(hex: "#0c0e12"),
        surfaceContainerLow:     Color(hex: "#181c22"),
        surfaceContainer:        Color(hex: "#1e2229"),
        surfaceContainerHigh:    Color(hex: "#262a32"),
        surfaceContainerHighest: Color(hex: "#2e323a"),
        surfaceDim:              Color(hex: "#0f1216"),

        onSurface:        Color(hex: "#dde0e5"),
        onSurfaceVariant: Color(hex: "#aeb2ba"),
        onBackground:     Color(hex: "#dde0e5"),

        outline:        Color(hex: "#7c8089"),
        outlineVariant: Color(hex: "#3a3e46"),

        error:          Color(hex: "#ff8a85"),
        warning:        Color(hex: "#d4a850"),
        inverseSurface: Color(hex: "#dde0e5")
    )
}

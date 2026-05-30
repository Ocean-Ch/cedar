import SwiftUI

// MARK: - Library Oak
// Warm vellum surface with a burnt-amber accent. Reads like an old reference
// library — drier and warmer than Forest Floor, no cooler greens.

extension Theme {
    static let libraryOak = Theme(
        id: "library-oak",
        name: "Library Oak",
        colorScheme: .light,

        primary:            Color(hex: "#6e3a14"),
        primaryContainer:   Color(hex: "#8a5230"),
        primaryFixed:       Color(hex: "#f0d4b6"),
        primaryFixedDim:    Color(hex: "#d6b791"),
        onPrimary:          Color(hex: "#ffffff"),
        onPrimaryContainer: Color(hex: "#b88a5c"),

        secondary:            Color(hex: "#6b4f2c"),
        secondaryContainer:   Color(hex: "#f7e1c2"),
        onSecondaryContainer: Color(hex: "#6e4f2a"),

        tertiary:          Color(hex: "#4c3a1c"),
        tertiaryContainer: Color(hex: "#6a5236"),
        tertiaryFixed:     Color(hex: "#ebdcc1"),
        tertiaryFixedDim:  Color(hex: "#cdbb9c"),

        surface:                 Color(hex: "#f8f1e6"),
        surfaceBright:           Color(hex: "#fbf6ed"),
        surfaceContainerLowest:  Color(hex: "#fffaf0"),
        surfaceContainerLow:     Color(hex: "#f3ebde"),
        surfaceContainer:        Color(hex: "#ede4d4"),
        surfaceContainerHigh:    Color(hex: "#e7decd"),
        surfaceContainerHighest: Color(hex: "#e0d7c5"),
        surfaceDim:              Color(hex: "#d4cbb9"),

        onSurface:        Color(hex: "#231d12"),
        onSurfaceVariant: Color(hex: "#4d4536"),
        onBackground:     Color(hex: "#231d12"),

        outline:        Color(hex: "#7d745f"),
        outlineVariant: Color(hex: "#c8c0aa"),

        error:          Color(hex: "#ba1a1a"),
        warning:        Color(hex: "#a07820"),
        inverseSurface: Color(hex: "#332b1c")
    )
}

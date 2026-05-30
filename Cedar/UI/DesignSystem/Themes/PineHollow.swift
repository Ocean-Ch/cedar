import SwiftUI

// MARK: - Pine Hollow
// Dark counterpart to Forest Floor. Deep moss-charcoal surfaces with a
// pale sage primary — the forest after dusk.

extension Theme {
    static let pineHollow = Theme(
        id: "pine-hollow",
        name: "Pine Hollow",
        colorScheme: .dark,

        primary:            Color(hex: "#a8c7b3"),
        primaryContainer:   Color(hex: "#3a574a"),
        primaryFixed:       Color(hex: "#2a4434"),
        primaryFixedDim:    Color(hex: "#4a6856"),
        onPrimary:          Color(hex: "#0a1810"),
        onPrimaryContainer: Color(hex: "#c8dccf"),

        secondary:            Color(hex: "#d3b3a6"),
        secondaryContainer:   Color(hex: "#553f37"),
        onSecondaryContainer: Color(hex: "#e7c8bb"),

        tertiary:          Color(hex: "#a3c1ad"),
        tertiaryContainer: Color(hex: "#365247"),
        tertiaryFixed:     Color(hex: "#2c4439"),
        tertiaryFixedDim:  Color(hex: "#475e51"),

        surface:                 Color(hex: "#161a17"),
        surfaceBright:           Color(hex: "#1f2421"),
        surfaceContainerLowest:  Color(hex: "#0e1110"),
        surfaceContainerLow:     Color(hex: "#1c211d"),
        surfaceContainer:        Color(hex: "#222824"),
        surfaceContainerHigh:    Color(hex: "#2a302c"),
        surfaceContainerHighest: Color(hex: "#333a36"),
        surfaceDim:              Color(hex: "#121613"),

        onSurface:        Color(hex: "#e8e2d4"),
        onSurfaceVariant: Color(hex: "#b8bcb4"),
        onBackground:     Color(hex: "#e8e2d4"),

        outline:        Color(hex: "#7a8079"),
        outlineVariant: Color(hex: "#3e433f"),

        error:          Color(hex: "#ff8a85"),
        warning:        Color(hex: "#d4a850"),
        inverseSurface: Color(hex: "#e8e2d4")
    )
}

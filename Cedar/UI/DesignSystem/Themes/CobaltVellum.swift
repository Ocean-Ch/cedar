import SwiftUI

// MARK: - Cobalt Vellum
// Cool off-white surface with a slate-cobalt accent. Reads quieter and more
// architectural than Forest Floor — closer to a working journal in a blue ink.

extension Theme {
    static let cobaltVellum = Theme(
        id: "cobalt-vellum",
        name: "Cobalt Vellum",
        colorScheme: .light,

        primary:            Color(hex: "#1f3a5f"),
        primaryContainer:   Color(hex: "#365478"),
        primaryFixed:       Color(hex: "#cad9ec"),
        primaryFixedDim:    Color(hex: "#a8becf"),
        onPrimary:          Color(hex: "#ffffff"),
        onPrimaryContainer: Color(hex: "#7e9bbb"),

        secondary:            Color(hex: "#4f6276"),
        secondaryContainer:   Color(hex: "#d5deea"),
        onSecondaryContainer: Color(hex: "#4d6275"),

        tertiary:          Color(hex: "#283545"),
        tertiaryContainer: Color(hex: "#3f4f63"),
        tertiaryFixed:     Color(hex: "#d4dde7"),
        tertiaryFixedDim:  Color(hex: "#aeb9c8"),

        surface:                 Color(hex: "#f5f5f1"),
        surfaceBright:           Color(hex: "#f8f8f5"),
        surfaceContainerLowest:  Color(hex: "#ffffff"),
        surfaceContainerLow:     Color(hex: "#eff0eb"),
        surfaceContainer:        Color(hex: "#e9ebe5"),
        surfaceContainerHigh:    Color(hex: "#e3e5df"),
        surfaceContainerHighest: Color(hex: "#dddfd8"),
        surfaceDim:              Color(hex: "#cfd1ca"),

        onSurface:        Color(hex: "#1a1c1f"),
        onSurfaceVariant: Color(hex: "#41464c"),
        onBackground:     Color(hex: "#1a1c1f"),

        outline:        Color(hex: "#727680"),
        outlineVariant: Color(hex: "#c0c4cd"),

        error:          Color(hex: "#ba1a1a"),
        warning:        Color(hex: "#9a6f1c"),
        inverseSurface: Color(hex: "#2c2f33")
    )
}

import SwiftUI

// MARK: - Forest Floor
// The original Cedar palette — forest green on warm parchment. Default.

extension Theme {
    static let forestFloor = Theme(
        id: "forest-floor",
        name: "Forest Floor",
        colorScheme: .light,

        primary:            Color(hex: "#173124"),
        primaryContainer:   Color(hex: "#2d4739"),
        primaryFixed:       Color(hex: "#ccead6"),
        primaryFixedDim:    Color(hex: "#b0cdbb"),
        onPrimary:          Color(hex: "#ffffff"),
        onPrimaryContainer: Color(hex: "#98b5a3"),

        secondary:            Color(hex: "#77574d"),
        secondaryContainer:   Color(hex: "#fed3c7"),
        onSecondaryContainer: Color(hex: "#795950"),

        tertiary:          Color(hex: "#1f3025"),
        tertiaryContainer: Color(hex: "#34463a"),
        tertiaryFixed:     Color(hex: "#d3e8d7"),
        tertiaryFixedDim:  Color(hex: "#b7cbbc"),

        surface:                 Color(hex: "#fcf9f4"),
        surfaceBright:           Color(hex: "#fcf9f4"),
        surfaceContainerLowest:  Color(hex: "#ffffff"),
        surfaceContainerLow:     Color(hex: "#f6f3ee"),
        surfaceContainer:        Color(hex: "#f0ede8"),
        surfaceContainerHigh:    Color(hex: "#ebe8e3"),
        surfaceContainerHighest: Color(hex: "#e5e2dd"),
        surfaceDim:              Color(hex: "#dcdad5"),

        onSurface:        Color(hex: "#1c1c19"),
        onSurfaceVariant: Color(hex: "#424844"),
        onBackground:     Color(hex: "#1c1c19"),

        outline:        Color(hex: "#727973"),
        outlineVariant: Color(hex: "#c2c8c2"),

        error:          Color(hex: "#ba1a1a"),
        warning:        Color(hex: "#a07820"),
        inverseSurface: Color(hex: "#31302d")
    )
}

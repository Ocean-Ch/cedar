import SwiftUI

// MARK: - Lamplit Oak
// Dark counterpart to Library Oak. Warm walnut surfaces lit by amber —
// a reading room past midnight.

extension Theme {
    static let lamplitOak = Theme(
        id: "lamplit-oak",
        name: "Lamplit Oak",
        colorScheme: .dark,

        primary:            Color(hex: "#e0b27a"),
        primaryContainer:   Color(hex: "#5a3a1c"),
        primaryFixed:       Color(hex: "#3f2810"),
        primaryFixedDim:    Color(hex: "#6e4a25"),
        onPrimary:          Color(hex: "#1a0f06"),
        onPrimaryContainer: Color(hex: "#f0cea0"),

        secondary:            Color(hex: "#d8b88a"),
        secondaryContainer:   Color(hex: "#534030"),
        onSecondaryContainer: Color(hex: "#ecd3b0"),

        tertiary:          Color(hex: "#c9b896"),
        tertiaryContainer: Color(hex: "#4e4030"),
        tertiaryFixed:     Color(hex: "#352a1c"),
        tertiaryFixedDim:  Color(hex: "#5d4f3d"),

        surface:                 Color(hex: "#1c1612"),
        surfaceBright:           Color(hex: "#26201b"),
        surfaceContainerLowest:  Color(hex: "#130e0a"),
        surfaceContainerLow:     Color(hex: "#221c17"),
        surfaceContainer:        Color(hex: "#29231d"),
        surfaceContainerHigh:    Color(hex: "#322b24"),
        surfaceContainerHighest: Color(hex: "#3b342c"),
        surfaceDim:              Color(hex: "#171210"),

        onSurface:        Color(hex: "#ede1ce"),
        onSurfaceVariant: Color(hex: "#bbb0a0"),
        onBackground:     Color(hex: "#ede1ce"),

        outline:        Color(hex: "#827767"),
        outlineVariant: Color(hex: "#443c33"),

        error:          Color(hex: "#ff8a85"),
        warning:        Color(hex: "#e0b85c"),
        inverseSurface: Color(hex: "#ede1ce")
    )
}

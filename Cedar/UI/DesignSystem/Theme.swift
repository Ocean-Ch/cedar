import SwiftUI

// MARK: - Theme
// A complete palette: every token the app needs, bundled. Selecting a theme
// swaps the entire surface + accent set in one shot. Concrete palettes live in
// `Themes/`. The active palette is stored on `Theme.current`, read by the
// `Color.app*` extensions in `AppColors.swift`.
//
// The `current` static is mutated only from the main actor (by `ThemeManager`).
// Cedar is a single-window macOS app; `nonisolated(unsafe)` is the pragmatic
// choice over wrapping every color read in `MainActor.assumeIsolated`.

struct Theme: Identifiable, Hashable {

    let id: String
    let name: String

    // ── Primary
    let primary: Color
    let primaryContainer: Color
    let primaryFixed: Color
    let primaryFixedDim: Color
    let onPrimary: Color
    let onPrimaryContainer: Color

    // ── Secondary
    let secondary: Color
    let secondaryContainer: Color
    let onSecondaryContainer: Color

    // ── Tertiary
    let tertiary: Color
    let tertiaryContainer: Color
    let tertiaryFixed: Color
    let tertiaryFixedDim: Color

    // ── Surface
    let surface: Color
    let surfaceBright: Color
    let surfaceContainerLowest: Color
    let surfaceContainerLow: Color
    let surfaceContainer: Color
    let surfaceContainerHigh: Color
    let surfaceContainerHighest: Color
    let surfaceDim: Color

    // ── Content
    let onSurface: Color
    let onSurfaceVariant: Color
    let onBackground: Color

    // ── Outline
    let outline: Color
    let outlineVariant: Color

    // ── Semantic
    let error: Color
    let warning: Color
    let inverseSurface: Color

    // MARK: Current palette (mutated by ThemeManager)
    nonisolated(unsafe) static var current: Theme = .forestFloor

    // MARK: All available palettes (registry — ordering = display order)
    static var all: [Theme] { [.forestFloor, .libraryOak, .cobaltVellum] }

    static func theme(forID id: String) -> Theme? {
        all.first { $0.id == id }
    }
}

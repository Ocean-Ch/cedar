import CoreGraphics

// MARK: - Spacing Scale
// Source of truth: docs/design-philosophy.md — "generous whitespace" principle.
// Use these constants everywhere. Never hardcode padding or spacing values.

enum AppSpacing {
    static let xs:  CGFloat = 4
    static let sm:  CGFloat = 8
    static let md:  CGFloat = 16
    static let lg:  CGFloat = 24
    static let xl:  CGFloat = 32
    static let xxl: CGFloat = 48

    /// Widest a screen's content column grows on the Mac. Past it the page
    /// keeps its width and the window's extra room becomes margin, so card
    /// rows and ledgers stay scannable on a wide or ultrawide display.
    static let pageMaxWidth: CGFloat = 1240
}

// MARK: - Corner Radius Scale
// Two shape families, never mixed within a control:
//   • Capsules (`full`) — controls: buttons, pills, toggles, chips, search.
//   • Rounded rectangles (`xl`) — surfaces: cards, panels, sheets, fields.
// `lg` / `default` are for small inner marks only (icon badges, swatches).

enum AppRadius {
    /// 2pt — minimal, almost square. Small chips, tags.
    static let `default`: CGFloat = 2
    /// 4pt — standard cards, inputs.
    static let lg:         CGFloat = 4
    /// 8pt — large panels, modals. Preferred for most containers.
    static let xl:         CGFloat = 8
    /// A true capsule at any height — pills, chips, segmented tracks,
    /// search. (Was 12pt, which drew almost-but-not-quite pills beside real
    /// `Capsule()`s.)
    static let full:       CGFloat = 999
}

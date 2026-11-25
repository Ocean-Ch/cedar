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
// Source of truth: docs/design-philosophy.md §4

enum AppRadius {
    /// 2pt — minimal, almost square. Small chips, tags.
    static let `default`: CGFloat = 2
    /// 4pt — standard cards, inputs.
    static let lg:         CGFloat = 4
    /// 8pt — large panels, modals. Preferred for most containers.
    static let xl:         CGFloat = 8
    /// 12pt — pills, avatar circles.
    static let full:       CGFloat = 12
}

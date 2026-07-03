import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - Design System Typography
// Source of truth: docs/design-philosophy.md §3 "Sophisticated Contrast"
//
// Serif (Cormorant Garamond) → wealth, permanence: display + headline tokens
// Sans  (Inter)              → utility, precision:  title + body + label tokens
//
// Custom fonts must be registered in Info.plist under UIAppFonts (macOS: ATSApplicationFontsPath
// or individual font keys). Font files live in Cedar/Resources/Fonts/.
// If the custom font is not found at runtime, .system falls back automatically.

// MARK: Font name constants

private enum FontName {
    // Cormorant Garamond postscript names
    static let cormorantLight   = "CormorantGaramond-Light"
    static let cormorantRegular = "CormorantGaramond-Regular"
    static let cormorantItalic  = "CormorantGaramond-Italic"
    static let cormorantLightItalic = "CormorantGaramond-LightItalic"

    // Inter postscript names
    static let interRegular    = "Inter-Regular"
    static let interMedium     = "Inter-Medium"
    static let interSemiBold   = "Inter-SemiBold"
}

// MARK: - Cormorant Garamond numeral fix
//
// Cormorant Garamond's default digit glyphs are old-style figures (proportional
// heights, some dipping below the baseline) — elegant in prose but reads as
// misaligned wherever a digit run sits next to a currency symbol or another
// digit run. The font ships lining ("lnum") and tabular ("tnum") figures as
// opt-in OpenType features; every serif token below turns them on. This has
// no effect on runs that contain no digits, so section titles like "Holdings"
// are unaffected — only numerals render differently.

private func cormorant(_ postscriptName: String, size: CGFloat) -> Font {
    #if os(macOS)
    let features: [[NSFontDescriptor.FeatureKey: Int]] = [
        [.typeIdentifier: kNumberCaseType, .selectorIdentifier: kUpperCaseNumbersSelector],
        [.typeIdentifier: kNumberSpacingType, .selectorIdentifier: kMonospacedNumbersSelector],
    ]
    let descriptor = NSFontDescriptor(name: postscriptName, size: size)
        .addingAttributes([.featureSettings: features])
    if let nsFont = NSFont(descriptor: descriptor, size: size) {
        return Font(nsFont)
    }
    #endif
    return Font.custom(postscriptName, size: size)
}

// MARK: - Font extension

extension Font {

    // ── Serif / Wealth tokens ──────────────────────────────────────────────

    /// 66pt · Light (300) — the dashboard's Aggregate Value hero figure.
    static var appDisplayXl: Font {
        cormorant(FontName.cormorantLight, size: 66)
    }

    /// 56pt · Light (300) — hero numbers: net worth, account totals.
    static var appDisplayLg: Font {
        cormorant(FontName.cormorantLight, size: 56)
    }

    /// 32pt · Regular (400) — page titles, section headers.
    static var appHeadline: Font {
        cormorant(FontName.cormorantRegular, size: 32)
    }

    /// 24pt · Regular (400) — sub-section titles, card headers.
    static var appHeadlineSm: Font {
        cormorant(FontName.cormorantRegular, size: 24)
    }

    /// 32pt · Italic — editorial quotes, archetype panels.
    static var appHeadlineItalic: Font {
        cormorant(FontName.cormorantItalic, size: 32)
    }

    /// 56pt · Light Italic — "Steady Oak" display moment.
    static var appDisplayLgItalic: Font {
        cormorant(FontName.cormorantLightItalic, size: 56)
    }

    // ── Sans / Utility tokens ──────────────────────────────────────────────

    /// 18pt · SemiBold (600) — column headers, action labels.
    static var appTitle: Font {
        Font.custom(FontName.interSemiBold, size: 18)
    }

    /// 14pt · Regular (400) — all paragraph and list text.
    static var appBody: Font {
        Font.custom(FontName.interRegular, size: 14)
    }

    /// 11pt · Medium (500) — section anchors, metadata, nav items.
    /// Apply `.appLabelStyle` modifier for uppercase + tracking.
    static var appLabel: Font {
        Font.custom(FontName.interMedium, size: 11)
    }

    /// 13pt · System monospaced — copyable config values shown verbatim
    /// (e.g. the Plaid OAuth redirect URI). Monospace signals "copy this
    /// exactly" and keeps long technical strings legible.
    static var appCode: Font {
        Font.system(size: 13, design: .monospaced)
    }
}

// MARK: - Label style modifier
// Combines the appLabel font with the mandatory ALL CAPS + +0.05em tracking.

struct AppLabelStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.appLabel)
            .textCase(.uppercase)
            .tracking(0.55)   // 0.05em × 11pt ≈ 0.55pt
    }
}

extension View {
    /// Applies the Label typography role: Inter 11pt Medium, ALL CAPS, +0.05em tracking.
    func appLabelStyle() -> some View {
        modifier(AppLabelStyle())
    }
}

// MARK: - Preview

#Preview("Type Scale") {
    VStack(alignment: .leading, spacing: 16) {
        Text("$124,830.00")
            .font(.appDisplayLg)
        Text("Dashboard")
            .font(.appHeadline)
        Text("Account Summary")
            .font(.appHeadlineSm)
        Text("COLUMN HEADER")
            .font(.appTitle)
        Text("Hudson Coffee Roasters · Food & Drink")
            .font(.appBody)
        Text("section anchor")
            .appLabelStyle()
    }
    .padding(32)
    .foregroundStyle(Color.appOnSurface)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.appSurface)
}

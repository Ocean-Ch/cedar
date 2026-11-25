import SwiftUI
#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import CoreText
import UIKit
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

enum FontName {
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

private func cormorant(_ postscriptName: String, size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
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
    return Font.custom(postscriptName, size: size, relativeTo: textStyle)
    #elseif canImport(UIKit)
    // Same lining + tabular figures as the AppKit path, then scaled through
    // UIFontMetrics so serif tokens follow Dynamic Type. Display sizes are
    // capped at 1.5× — money heroes should grow with the user's setting, but
    // an unbounded 66pt→160pt hero shreds every layout it headlines.
    let features: [[UIFontDescriptor.FeatureKey: Int]] = [
        [.type: kNumberCaseType, .selector: kUpperCaseNumbersSelector],
        [.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector],
    ]
    let descriptor = UIFontDescriptor(name: postscriptName, size: size)
        .addingAttributes([.featureSettings: features])
    let scaled = UIFontMetrics(forTextStyle: textStyle.uiTextStyle)
        .scaledFont(for: UIFont(descriptor: descriptor, size: size), maximumPointSize: size * 1.5)
    return Font(scaled)
    #else
    return Font.custom(postscriptName, size: size, relativeTo: textStyle)
    #endif
}

#if canImport(UIKit) && !os(macOS)
private extension Font.TextStyle {
    /// UIFontMetrics wants the UIKit spelling of the style.
    var uiTextStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title:      .title1
        case .title2:     .title2
        case .title3:     .title3
        case .headline:   .headline
        case .subheadline: .subheadline
        case .callout:    .callout
        case .footnote:   .footnote
        case .caption:    .caption1
        case .caption2:   .caption2
        default:          .body
        }
    }
}
#endif

// MARK: - Font extension

extension Font {

    // ── Serif / Wealth tokens ──────────────────────────────────────────────

    /// 66pt · Light (300) — the dashboard's net worth hero figure.
    static var appDisplayXl: Font {
        cormorant(FontName.cormorantLight, size: 66, relativeTo: .largeTitle)
    }

    /// 56pt · Light (300) — hero numbers: net worth, account totals.
    static var appDisplayLg: Font {
        cormorant(FontName.cormorantLight, size: 56, relativeTo: .largeTitle)
    }

    /// 44pt · Light (300) — the amount a form is about (new transaction,
    /// account balance). A form is a working surface, not a hero moment.
    static var appDisplayMd: Font {
        cormorant(FontName.cormorantLight, size: 44, relativeTo: .largeTitle)
    }

    /// 32pt · Regular (400) — page titles, section headers.
    static var appHeadline: Font {
        cormorant(FontName.cormorantRegular, size: 32, relativeTo: .title)
    }

    /// 24pt · Regular (400) — sub-section titles, card headers.
    static var appHeadlineSm: Font {
        cormorant(FontName.cormorantRegular, size: 24, relativeTo: .title2)
    }

    /// Regular serif at a caller-chosen size, for the one place type must
    /// scale with geometry rather than hierarchy: the label inside a ring
    /// chart, which shrinks with the chart. Clamped so it never drops below
    /// a legible size or grows past the headline token.
    static func appSerifFitted(_ size: CGFloat) -> Font {
        cormorant(FontName.cormorantRegular, size: min(max(size, 14), 24), relativeTo: .title2)
    }

    /// 32pt · Italic — editorial quotes, archetype panels.
    static var appHeadlineItalic: Font {
        cormorant(FontName.cormorantItalic, size: 32, relativeTo: .title)
    }

    /// 56pt · Light Italic — "Steady Oak" display moment.
    static var appDisplayLgItalic: Font {
        cormorant(FontName.cormorantLightItalic, size: 56, relativeTo: .largeTitle)
    }

    // ── Sans / Utility tokens ──────────────────────────────────────────────
    // `relativeTo:` opts each token into Dynamic Type on iOS; macOS has no
    // user text-size setting, so these render at their base size there.

    /// 18pt · SemiBold (600) — column headers, action labels.
    static var appTitle: Font {
        Font.custom(FontName.interSemiBold, size: 18, relativeTo: .headline)
    }

    /// 14pt · Regular (400) — all paragraph and list text.
    static var appBody: Font {
        Font.custom(FontName.interRegular, size: 14, relativeTo: .body)
    }

    /// 11pt · Medium (500) — section anchors, metadata, nav items.
    /// Apply `.appLabelStyle` modifier for uppercase + tracking.
    static var appLabel: Font {
        Font.custom(FontName.interMedium, size: 11, relativeTo: .caption)
    }

    /// 12pt · Regular (400) — supporting sentences under a control. Use
    /// via `.appCaptionStyle()`; never uppercased.
    static var appCaption: Font {
        Font.custom(FontName.interRegular, size: 12, relativeTo: .caption)
    }

    /// 13pt · System monospaced — copyable config values shown verbatim
    /// (e.g. the Plaid OAuth redirect URI). Monospace signals "copy this
    /// exactly" and keeps long technical strings legible.
    static var appCode: Font {
        #if os(macOS)
        // macOS text styles run smaller (footnote is 10pt) — keep the fixed
        // 13pt that the desktop design was tuned against.
        Font.system(size: 13, design: .monospaced)
        #else
        Font.system(.footnote, design: .monospaced)   // 13pt at default size
        #endif
    }
}

// MARK: - Caption style modifier
// Sentences that support a control — a setting's explanation, a sheet's
// footnote. Sentence case: ALL CAPS is for short labels; a capitalised
// sentence is shouted, and harder to read.

struct AppCaptionStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.appCaption)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Applies the Caption typography role: Inter 12pt Regular, sentence case.
    func appCaptionStyle() -> some View {
        modifier(AppCaptionStyle())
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

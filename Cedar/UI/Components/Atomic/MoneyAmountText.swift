import SwiftUI

// MARK: - MoneyAmountText
// Renders one or more `MoneyFormat.MoneyParts` as a single styled run: each
// currency prefix (e.g. "US$", "CA$") a step smaller and muted, its numeral
// full-size in the primary tone. Multiple parts (per-currency mode) join with
// " · " at the prefix's smaller weight, matching DeltaPill's separator
// treatment. Built on `Text` concatenation rather than an HStack so styling
// survives line-wrapping on narrow widths.

struct MoneyAmountText: View {
    let parts: [MoneyFormat.MoneyParts]
    var numeralFont: Font = .appDisplayLg
    var prefixFont: Font = .appLabel
    var numeralColor: Color = .appOnSurface
    var prefixColor: Color = .appOnSurfaceVariant

    var body: some View {
        parts.enumerated().reduce(Text("")) { line, entry in
            let (index, part) = entry
            // Sign renders at prefix scale but in the numeral's tone — full
            // numeral size it dwarfs the prefix into a floating dash, muted
            // prefix tone it disappears; small-but-bright reads as the
            // number's sign.
            var segment = Text(part.sign)
                .font(prefixFont)
                .foregroundStyle(numeralColor)
            + Text(part.prefix)
                .font(prefixFont)
                .foregroundStyle(prefixColor)
            + Text(part.numeral)
                .font(numeralFont)
                .foregroundStyle(numeralColor)

            if index > 0 {
                let separator = Text(" · ")
                    .font(prefixFont)
                    .foregroundStyle(prefixColor)
                segment = separator + segment
            }
            return line + segment
        }
    }
}

// MARK: - Preview

#Preview("MoneyAmountText") {
    VStack(alignment: .leading, spacing: AppSpacing.xl) {
        MoneyAmountText(
            parts: [MoneyFormat.singleParts(236765, currency: "USD")],
            numeralFont: .appDisplayXl,
            prefixFont: .appHeadlineSm
        )
        MoneyAmountText(
            parts: [MoneyFormat.singleParts(-799, currency: "USD")],
            numeralFont: .appDisplayXl,
            prefixFont: .appHeadlineSm
        )
        MoneyAmountText(
            parts: [
                MoneyFormat.singleParts(236765, currency: "USD"),
                MoneyFormat.singleParts(64075, currency: "CAD"),
            ],
            numeralFont: .appDisplayXl,
            prefixFont: .appHeadlineSm
        )
        MoneyAmountText(
            parts: [MoneyFormat.singleParts(8101.70, currency: "CAD", fractionDigits: 2)],
            numeralFont: .appHeadlineSm,
            prefixFont: .appLabel
        )
    }
    .padding(AppSpacing.xl)
    .foregroundStyle(Color.appPrimary)
    .background(Color.appSurface)
}

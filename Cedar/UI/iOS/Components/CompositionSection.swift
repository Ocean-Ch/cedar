#if os(iOS)
import SwiftUI

// MARK: - CompositionSection
// Assets vs liabilities at a glance — the phone rendering of the desktop
// `BalanceCompositionStrip`. Two serif figures anchor the margins, one
// stacked bar underlines them, and the legend lists each group with its
// amount. Sits on the page surface, not in a card.

struct CompositionSection: View {
    let assetSlices: [BalanceCompositionSlice]
    let liabilitySlices: [BalanceCompositionSlice]
    let currencyCode: String

    private var assetsTotal: Decimal { assetSlices.reduce(0) { $0 + $1.amount } }
    private var liabilitiesTotal: Decimal { liabilitySlices.reduce(0) { $0 + $1.amount } }
    private var totalMass: Decimal { assetsTotal + liabilitiesTotal }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(alignment: .top) {
                stat(label: "Assets", value: assetsTotal, tint: Color.appPrimary, alignment: .leading)
                Spacer(minLength: AppSpacing.lg)
                stat(label: "Liabilities", value: liabilitiesTotal, tint: Color.appSecondary, alignment: .trailing)
            }
            bar
            legend
        }
    }

    private func stat(label: String, value: Decimal, tint: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: AppSpacing.xs) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            MoneyAmountText(
                parts: [MoneyFormat.singleParts(value, currency: currencyCode, fractionDigits: 0)],
                numeralFont: .appHeadline,
                prefixFont: .appLabel,
                numeralColor: tint,
                prefixColor: tint.opacity(0.7)
            )
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    private var bar: some View {
        GeometryReader { geo in
            if totalMass > 0 {
                HStack(spacing: 2) {
                    side(slices: assetSlices, width: geo.size.width * share(assetsTotal, of: totalMass))
                    side(slices: liabilitySlices, width: geo.size.width * share(liabilitiesTotal, of: totalMass))
                }
            } else {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.appOutlineVariant.opacity(0.4))
                    .frame(height: 10)
            }
        }
        .frame(height: 10)
    }

    @ViewBuilder
    private func side(slices: [BalanceCompositionSlice], width: CGFloat) -> some View {
        let total = slices.reduce(Decimal.zero) { $0 + $1.amount }
        if total > 0, width > 0 {
            HStack(spacing: 1) {
                ForEach(slices) { slice in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(slice.color)
                        .frame(width: max(4, width * share(slice.amount, of: total)))
                }
            }
        } else {
            Color.clear.frame(width: 0)
        }
    }

    private func share(_ part: Decimal, of whole: Decimal) -> CGFloat {
        guard whole > 0 else { return 0 }
        return CGFloat(NSDecimalNumber(decimal: part / whole).doubleValue)
    }

    /// One line per group; assets lead, liabilities trail, mirroring the bar.
    private var legend: some View {
        WrapLayout(spacing: AppSpacing.md) {
            ForEach(assetSlices + liabilitySlices) { slice in
                HStack(spacing: AppSpacing.xs) {
                    Circle().fill(slice.color).frame(width: 7, height: 7)
                    Text(slice.label)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                    Text(MoneyFormat.single(slice.amount, currency: currencyCode, fractionDigits: 0))
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurface)
                        .monospacedDigit()
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
    }
}
#endif

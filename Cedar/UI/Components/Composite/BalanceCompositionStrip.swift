import SwiftUI

// MARK: - BalanceCompositionStrip
// Balance-sheet anatomy for the Accounts screen. One full-width card with:
//   • Top row: ASSETS (with total) on the left, LIABILITIES (with total) on
//     the right. Each side stays anchored to its edge so the label sits
//     directly above its segment in the bar.
//   • Middle: a single stacked bar split assets|liabilities, with each side
//     further sub-divided into per-group sub-segments (Cash, Investments
//     within assets; Credit within liabilities). Sub-segments use opacity
//     variants of the side's tint so the family stays legible at a glance.
//   • Bottom: a one-line legend showing each group's amount, mirroring the
//     bar's segmentation. Lets the user read the breakdown without hover.
//
// Empty state: zero totals, neutral muted track, no legend. The bar never
// collapses to a void — it always carries the "nothing here yet" signal.

struct BalanceCompositionSlice: Identifiable {
    let id: String
    let label: String
    let amount: Decimal
    let color: Color
}

struct BalanceCompositionStrip: View {
    let assetSlices: [BalanceCompositionSlice]
    let liabilitySlices: [BalanceCompositionSlice]
    let currencyCode: String

    private var assetsTotal: Decimal { assetSlices.reduce(0) { $0 + $1.amount } }
    private var liabilitiesTotal: Decimal { liabilitySlices.reduce(0) { $0 + $1.amount } }
    private var totalMass: Decimal { assetsTotal + liabilitiesTotal }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            headerRow
            compositionBar
            if !assetSlices.isEmpty || !liabilitySlices.isEmpty {
                legendRow
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    // MARK: Header

    private var headerRow: some View {
        HStack(alignment: .top) {
            sideStat(label: "ASSETS", value: assetsTotal, tint: Color.appPrimary, alignment: .leading)
            Spacer(minLength: AppSpacing.xl)
            sideStat(label: "LIABILITIES", value: liabilitiesTotal, tint: Color.appSecondary, alignment: .trailing)
        }
    }

    private func sideStat(label: String, value: Decimal, tint: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: AppSpacing.xs) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            Text(formatted(value))
                .font(.appHeadlineSm)
                .foregroundStyle(tint)
                .monospacedDigit()
        }
    }

    // MARK: Bar
    // One stacked bar with per-group sub-segments inside each side. The
    // 2pt gap between assets and liabilities preserves the spatial mapping
    // back to the header (ASSETS left, LIABILITIES right); 1pt gaps inside
    // each side separate sub-segments without breaking the family read.

    private var compositionBar: some View {
        GeometryReader { geo in
            if totalMass > 0 {
                HStack(spacing: 2) {
                    sideBar(slices: assetSlices, width: geo.size.width * shareFraction(of: assetsTotal))
                    sideBar(slices: liabilitySlices, width: geo.size.width * shareFraction(of: liabilitiesTotal))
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
    private func sideBar(slices: [BalanceCompositionSlice], width: CGFloat) -> some View {
        let total = slices.reduce(Decimal.zero) { $0 + $1.amount }
        if total > 0, width > 0 {
            HStack(spacing: 1) {
                ForEach(slices) { slice in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(slice.color)
                        .frame(width: max(4, width * sliceShare(slice.amount, of: total)))
                }
            }
        } else {
            Color.clear.frame(width: 0)
        }
    }

    private func shareFraction(of amount: Decimal) -> CGFloat {
        guard totalMass > 0 else { return 0 }
        return CGFloat(NSDecimalNumber(decimal: amount / totalMass).doubleValue)
    }

    private func sliceShare(_ slice: Decimal, of total: Decimal) -> CGFloat {
        guard total > 0 else { return 0 }
        return CGFloat(NSDecimalNumber(decimal: slice / total).doubleValue)
    }

    // MARK: Legend
    // Assets-side groups read leading; liabilities-side groups read trailing.
    // Each item is a single colored dot + label + amount so the user can map
    // dot color back to the bar segment above it.

    private var legendRow: some View {
        // Desktop reads assets leading / liabilities trailing on one line;
        // the iPhone card is too narrow for three amount-carrying items, so
        // the legend stacks — assets first, mirroring the bar's left-to-right
        // order — rather than crushing each item into letter-wrap.
        #if os(iOS)
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            ForEach(assetSlices) { slice in
                legendItem(slice)
            }
            ForEach(liabilitySlices) { slice in
                legendItem(slice)
            }
        }
        #else
        HStack(alignment: .top, spacing: AppSpacing.lg) {
            legendItems(slices: assetSlices)
            Spacer(minLength: AppSpacing.md)
            legendItems(slices: liabilitySlices, alignment: .trailing)
        }
        #endif
    }

    private func legendItems(slices: [BalanceCompositionSlice], alignment: HorizontalAlignment = .leading) -> some View {
        HStack(spacing: AppSpacing.md) {
            if alignment == .trailing { Spacer(minLength: 0) }
            ForEach(slices) { slice in
                legendItem(slice)
            }
            if alignment == .leading { Spacer(minLength: 0) }
        }
    }

    private func legendItem(_ slice: BalanceCompositionSlice) -> some View {
        HStack(spacing: AppSpacing.xs) {
            Circle()
                .fill(slice.color)
                .frame(width: 6, height: 6)
            Text(slice.label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            Text(formatted(slice.amount))
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurface)
                .monospacedDigit()
        }
        .lineLimit(1)
        .fixedSize()
    }

    // MARK: Formatting

    private func formatted(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).doubleValue
            .formatted(.currency(code: currencyCode).precision(.fractionLength(0)))
    }
}

// MARK: - Preview

#Preview("BalanceCompositionStrip") {
    VStack(spacing: AppSpacing.lg) {
        BalanceCompositionStrip(
            assetSlices: [
                .init(id: "cash", label: "Cash", amount: 30_000, color: .appPrimary),
                .init(id: "inv",  label: "Investments", amount: 85_000, color: .appPrimary.opacity(0.55)),
            ],
            liabilitySlices: [
                .init(id: "credit", label: "Credit", amount: 16_918, color: .appSecondaryContainer),
            ],
            currencyCode: "USD"
        )
        BalanceCompositionStrip(
            assetSlices: [
                .init(id: "cash", label: "Cash", amount: 215_400, color: .appPrimary),
            ],
            liabilitySlices: [],
            currencyCode: "USD"
        )
        BalanceCompositionStrip(
            assetSlices: [],
            liabilitySlices: [],
            currencyCode: "USD"
        )
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

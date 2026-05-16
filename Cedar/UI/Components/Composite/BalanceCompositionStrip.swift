import SwiftUI

// MARK: - BalanceCompositionStrip
// Balance-sheet anatomy for the Accounts screen. Two stats — ASSETS on the
// left, LIABILITIES on the right — sit directly above the two-segment bar so
// each label maps spatially onto its segment. Net is intentionally absent
// here: the dashboard hero already carries that figure, and this strip's
// job is *anatomy* (what's owned vs owed), not the derived result.
//
// Color tokens follow the rest of the app's negative-state pattern
// (DeltaPill, StatCard): `appSecondaryContainer` — the design system's
// literal "overspend backgrounds" token — fills the liability segment,
// while `appSecondary` carries the text. Using the foreground-layer color
// for a wide solid fill is what made the previous version read as muddy
// brown — wrong tier of the token system for that surface area.

struct BalanceCompositionStrip: View {
    let assets: Decimal
    let liabilities: Decimal
    let currencyCode: String

    private var totalMass: Decimal { assets + liabilities }

    private var assetShare: Double {
        guard totalMass > 0 else { return 0 }
        return NSDecimalNumber(decimal: assets / totalMass).doubleValue
    }

    private var liabilityShare: Double {
        guard totalMass > 0 else { return 0 }
        return NSDecimalNumber(decimal: liabilities / totalMass).doubleValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            statsRow
            compositionBar
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    // MARK: Stats row
    // ASSETS hugs the leading edge, LIABILITIES hugs the trailing edge —
    // each lives directly above its bar segment so the eye reads label →
    // bar without any spatial detour.

    private var statsRow: some View {
        HStack(alignment: .top) {
            stat(
                label: "ASSETS",
                value: assets,
                tint: Color.appPrimary,
                alignment: .leading
            )
            Spacer(minLength: AppSpacing.xl)
            stat(
                label: "LIABILITIES",
                value: liabilities,
                tint: Color.appSecondary,
                alignment: .trailing
            )
        }
    }

    private func stat(label: String, value: Decimal, tint: Color, alignment: HorizontalAlignment) -> some View {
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

    // MARK: Composition bar

    /// Two-segment horizontal bar — assets on the left, liabilities on the
    /// right. Widths are proportional to each side's share of total mass.
    /// Falls back to a muted neutral track when both sides are zero so the
    /// strip never collapses to an empty void.
    private var compositionBar: some View {
        GeometryReader { geo in
            if totalMass > 0 {
                HStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.appPrimary)
                        .frame(width: max(6, geo.size.width * assetShare))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.appSecondaryContainer)
                        .frame(width: max(6, geo.size.width * liabilityShare))
                }
            } else {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.appOutlineVariant.opacity(0.4))
                    .frame(height: 12)
            }
        }
        .frame(height: 12)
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
        BalanceCompositionStrip(assets: 30_000, liabilities: 16_918, currencyCode: "USD")
        BalanceCompositionStrip(assets: 215_400, liabilities: 0, currencyCode: "USD")
        BalanceCompositionStrip(assets: 0, liabilities: 0, currencyCode: "USD")
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

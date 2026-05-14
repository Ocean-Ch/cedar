import SwiftUI

// MARK: - BalanceCompositionStrip
// Balance-sheet anatomy for the Accounts screen. Mirrors the dashboard's
// stacked-share visual vocabulary (CategoryDistributionPanel) but answers a
// different question: how is net worth split between what's owned and what's
// owed, *right now*. Three eyebrow stats (ASSETS · LIABILITIES · NET) sit
// above a two-segment bar whose proportions encode the same numbers.

struct BalanceCompositionStrip: View {
    let assets: Decimal
    let liabilities: Decimal
    let currencyCode: String

    private var net: Decimal { assets - liabilities }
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

    private var statsRow: some View {
        HStack(alignment: .top, spacing: AppSpacing.xl) {
            stat(label: "ASSETS", value: assets, tint: Color.appPrimary)
            stat(label: "LIABILITIES", value: liabilities, tint: Color.appError)
            Spacer(minLength: AppSpacing.lg)
            netStat
        }
    }

    private func stat(label: String, value: Decimal, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            Text(formatted(value))
                .font(.appHeadlineSm)
                .foregroundStyle(tint)
                .monospacedDigit()
        }
    }

    private var netStat: some View {
        VStack(alignment: .trailing, spacing: AppSpacing.xs) {
            Text("NET")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            Text(formatted(net))
                .font(.appHeadlineSm)
                .foregroundStyle(net >= 0 ? Color.appPrimary : Color.appError)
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
                        .fill(Color.appError)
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

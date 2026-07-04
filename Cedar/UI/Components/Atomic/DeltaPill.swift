import SwiftUI

// MARK: - DeltaPill
// Compact percent-change indicator used on the dashboard hero and per-account
// cards. Visual language: small arrow + monospaced figure, optional context
// qualifier rendered after a thin separator. Color flips on sign so a glance
// is enough to read direction without the user having to parse the value.
//
// `isPositive` drives the *tint* (good vs. attention). The arrow direction
// defaults to it — the wealth case, where up == good. Callers where the literal
// direction and the sentiment diverge (Spend: more spending points up but reads
// as caution) pass `arrowUp` explicitly to break that coupling. Same house
// convention as a credit account's "paid down" flow — a down arrow that still
// reads positive. See `AccountCard`.

struct DeltaPill: View {
    let label: String
    /// Optional period qualifier rendered after a thin separator — e.g. "MTD"
    /// next to the headline aggregate, so the pill's window is unambiguous.
    var context: String? = nil
    let isPositive: Bool
    /// Literal arrow direction. Defaults to `isPositive` so existing wealth-style
    /// call sites are unchanged; pass explicitly when direction and sentiment
    /// diverge (up + attention tint for rising spend).
    var arrowUp: Bool? = nil

    private var pointsUp: Bool { arrowUp ?? isPositive }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: pointsUp ? "arrow.up.right" : "arrow.down.right")
                .font(.system(size: 9, weight: .semibold))
            Text(label)
                .appLabelStyle()
                .monospacedDigit()
            if let context {
                Text("·")
                    .appLabelStyle()
                    .opacity(0.5)
                Text(context)
                    .appLabelStyle()
                    .opacity(0.85)
            }
        }
        .foregroundStyle(isPositive ? Color.appPrimary : Color.appOnSecondaryContainer)
        .padding(.horizontal, AppSpacing.sm)
        .padding(.vertical, 4)
        .background(
            isPositive ? Color.appPrimaryFixed : Color.appSecondaryContainer
        )
        .clipShape(Capsule())
    }
}

// MARK: - Preview

#Preview("DeltaPill") {
    VStack(alignment: .leading, spacing: AppSpacing.lg) {
        HStack(spacing: AppSpacing.lg) {
            DeltaPill(label: "+12.4%", context: "MTD", isPositive: true)
            DeltaPill(label: "-3.1%", context: "1M", isPositive: false)
            DeltaPill(label: "+8.7%", isPositive: true)
        }
        // Spend convention: arrow is literal (up = more), tint is inverted
        // (more spending = attention, less = positive).
        HStack(spacing: AppSpacing.lg) {
            DeltaPill(label: "+12%", context: "vs last month", isPositive: false, arrowUp: true)
            DeltaPill(label: "-8%", context: "vs last month", isPositive: true, arrowUp: false)
        }
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

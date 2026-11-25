import SwiftUI

// MARK: - DeltaPill
// Compact percent-change indicator used on the dashboard hero and per-account
// cards. Visual language: small arrow + monospaced figure, optional context
// qualifier rendered after a thin separator. Color flips on sign so a glance
// is enough to read direction without the user having to parse the value.

struct DeltaPill: View {
    let label: String
    /// Optional period qualifier rendered after a thin separator — e.g. "MTD"
    /// next to the headline aggregate, so the pill's window is unambiguous.
    var context: String? = nil
    let isPositive: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: isPositive ? "arrow.up.right" : "arrow.down.right")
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
        .lineLimit(1)
        // A figure must never break across lines ("+15." / "9%").
        .fixedSize()
    }
}

// MARK: - Preview

#Preview("DeltaPill") {
    HStack(spacing: AppSpacing.lg) {
        DeltaPill(label: "+12.4%", context: "MTD", isPositive: true)
        DeltaPill(label: "-3.1%", context: "1M", isPositive: false)
        DeltaPill(label: "+8.7%", isPositive: true)
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

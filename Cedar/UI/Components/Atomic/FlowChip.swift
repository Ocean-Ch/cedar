import SwiftUI

// MARK: - FlowChip
// Tiny arrow + amount + label unit for inline flow summaries — the Account
// Detail header chips and the Transactions summary strip. Chips in a row are
// joined with `FlowChip.Separator`, the same middle-dot used between them.

struct FlowChip: View {
    let amount: String
    let label: String
    let arrow: String
    let arrowTint: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: arrow)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(arrowTint)
            Text(amount)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .monospacedDigit()
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.65))
        }
    }

    struct Separator: View {
        var body: some View {
            Text("·")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.4))
        }
    }
}

// MARK: - Preview

#Preview("FlowChip") {
    HStack(spacing: AppSpacing.sm) {
        FlowChip(amount: "US$5,622", label: "in", arrow: "arrow.up.right", arrowTint: Color.appPrimary.opacity(0.7))
        FlowChip.Separator()
        FlowChip(amount: "US$4,210", label: "out", arrow: "arrow.down.right", arrowTint: Color.appOnSecondaryContainer.opacity(0.7))
    }
    .padding()
    .background(Color.appSurface)
}

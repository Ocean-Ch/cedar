import SwiftUI

// MARK: - TaperedBranchDivider
// The one allowed structural break in the Cedar visual vocabulary. A 1pt-tall
// horizontal gradient that fades to transparent at both edges — never a flat
// line, never a 100% opaque border. Used sparingly: sidebar primary/secondary
// split, Budgets hero/ledger split. If you reach for `Divider()` or a
// Rectangle stroke, this is what you actually want.

struct TaperedBranchDivider: View {
    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [.clear, Color.appTertiaryFixedDim, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 1)
    }
}

#Preview {
    VStack(spacing: AppSpacing.lg) {
        Text("Above the branch")
            .font(.appBody)
        TaperedBranchDivider()
        Text("Below the branch")
            .font(.appBody)
    }
    .padding(AppSpacing.xl)
    .frame(width: 360)
    .background(Color.appSurface)
}

import SwiftUI

// MARK: - BudgetProgressBar
// Thin 4pt bar showing spent/total ratio.
// Under `nearAt`: primary fill.
// Up to 99%:      warning amber.
// 100%+:      secondary (terracotta overspend signal).
// Track:      surfaceContainerHigh.

struct BudgetProgressBar: View {
    let spent: Double
    let total: Double
    /// Where the bar turns amber. Budgets pass their own threshold.
    var nearAt: Double = 0.8

    private var ratio: Double {
        guard total > 0 else { return 0 }
        return min(spent / total, 1.0)
    }

    private var fillColor: Color {
        let pct = total > 0 ? spent / total : 0
        if pct >= 1.0 { return Color.appSecondary }
        if pct >= nearAt { return Color.appWarning }
        return Color.appPrimary
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                // Track
                RoundedRectangle(cornerRadius: AppRadius.full)
                    .fill(Color.appSurfaceContainerHigh)

                // Fill
                RoundedRectangle(cornerRadius: AppRadius.full)
                    .fill(fillColor)
                    .frame(width: geo.size.width * ratio)
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Preview

#Preview("BudgetProgressBar") {
    VStack(spacing: AppSpacing.lg) {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("Under budget (60%)").font(.appLabel)
            BudgetProgressBar(spent: 600, total: 1000)
        }
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("Warning (85%)").font(.appLabel)
            BudgetProgressBar(spent: 850, total: 1000)
        }
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("Overspent (120%)").font(.appLabel)
            BudgetProgressBar(spent: 1200, total: 1000)
        }
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

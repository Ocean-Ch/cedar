import SwiftUI

// MARK: - StatCard Visual Variant

enum StatCardVariant {
    /// White background, dark text — default for most stat contexts.
    case light
    /// Primary-filled background, on-primary text — used for hero stat cards.
    case dark
}

// MARK: - StatCard
// Summary stat displayed on the Transactions screen and elsewhere.
// Shows an uppercase label, a large value, and an optional delta badge.

struct StatCard: View {
    let label: String
    let value: String
    var delta: String? = nil
    var variant: StatCardVariant = .light

    private var backgroundColor: Color {
        variant == .dark ? Color.appPrimary : Color.appSurfaceContainerLowest
    }

    private var labelColor: Color {
        variant == .dark ? Color.appOnPrimary.opacity(0.7) : Color.appOnSurfaceVariant
    }

    private var valueColor: Color {
        variant == .dark ? Color.appOnPrimary : Color.appOnSurface
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(labelColor)

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                // An aggregate figure: wealth in serif (docs/product.md).
                Text(value)
                    .font(.appHeadlineSm)
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                if let delta {
                    deltaBadge(delta)
                }
            }
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    @ViewBuilder
    private func deltaBadge(_ text: String) -> some View {
        let isPositive = text.hasPrefix("+")
        Text(text)
            .font(.appLabel)
            .tracking(0.55)
            .foregroundStyle(isPositive ? Color.appPrimary : Color.appSecondary)
            .padding(.horizontal, AppSpacing.xs + 2)
            .padding(.vertical, 2)
            .background(
                isPositive
                    ? Color.appPrimaryFixed.opacity(0.4)
                    : Color.appSecondaryContainer.opacity(0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}

// MARK: - Preview

#Preview("StatCard") {
    HStack(spacing: AppSpacing.md) {
        StatCard(label: "Net Outflow", value: "-$3,241.00", delta: "+12%", variant: .dark)
        StatCard(label: "Total Deposits", value: "$8,500.00", delta: "+4.2%", variant: .dark)
        StatCard(label: "Avg Transaction", value: "$142.30", variant: .light)
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

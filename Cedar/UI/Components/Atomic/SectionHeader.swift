import SwiftUI

// MARK: - SectionHeader
// Left: title + optional subtitle.
// Right: optional action label with tap handler.
// No divider — section content handles visual separation via background.

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionLabel: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimary)
                if let subtitle {
                    Text(subtitle)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
            Spacer()

            if let actionLabel, let onAction {
                Button {
                    onAction()
                } label: {
                    Text(actionLabel)
                        .appLabelStyle()
                        .foregroundStyle(Color.appPrimary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Preview

#Preview("SectionHeader") {
    VStack(spacing: AppSpacing.lg) {
        SectionHeader(title: "Recent Activity")
        SectionHeader(
            title: "Recent Activity",
            subtitle: "The Daily Ledger Entries",
            actionLabel: "Export CSV",
            onAction: {}
        )
        SectionHeader(
            title: "Allocation Ledger",
            subtitle: "Monthly Categories",
            actionLabel: "Manage Budget →",
            onAction: {}
        )
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

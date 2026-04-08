import SwiftUI

// MARK: - SectionHeader
// Left: title in label style (uppercase, onSurfaceVariant).
// Right: optional action label with tap handler.
// No divider — section content handles visual separation via background.

struct SectionHeader: View {
    let title: String
    var actionLabel: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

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
            title: "The Daily Ledger Entries",
            actionLabel: "Export CSV",
            onAction: {}
        )
        SectionHeader(title: "Allocation Ledger", actionLabel: "Manage Budget →", onAction: {})
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}

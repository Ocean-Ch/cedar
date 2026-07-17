import SwiftUI

// MARK: - Sidebar

struct SidebarView: View {
    let selection: SidebarDestination
    /// Fires on every nav item click — including the already-selected one —
    /// so the shell can pop an open drill-in even when the selection value
    /// itself won't change.
    let onSelect: (SidebarDestination) -> Void

    // Top-level nav items
    private let primaryItems: [SidebarDestination] = [
        .dashboard, .accounts, .transactions, .categories, .budgets
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.xl)
                .padding(.bottom, AppSpacing.lg)

            // Primary nav
            VStack(alignment: .leading, spacing: 2) {
                ForEach(primaryItems, id: \.self) { item in
                    navItem(item)
                }
            }

            TaperedBranchDivider()
                .padding(.vertical, AppSpacing.md)
                .padding(.horizontal, AppSpacing.lg)

            // Secondary nav. Settings routes; Help is a placeholder until
            // its destination exists.
            VStack(alignment: .leading, spacing: 2) {
                navItem(.settings)
                secondaryNavItem(icon: "questionmark.circle", label: "Help")
            }

            Spacer()

            footerAvatar
                .padding(.horizontal, AppSpacing.lg)
                .padding(.bottom, AppSpacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.appSurfaceContainerLow)
    }

    // MARK: Header

    private var header: some View {
        Text("Cedar")
            .font(.appHeadlineSm)
            .foregroundStyle(Color.appOnSurface)
    }

    // MARK: Nav Items

    private func navItem(_ destination: SidebarDestination) -> some View {
        SidebarNavItem(
            icon: destination.icon,
            label: destination.label,
            isActive: selection == destination,
            action: { onSelect(destination) }
        )
    }

    /// Settings / Help — no destination routing yet. Same rendering as the
    /// primary nav items but always inactive and tap is a no-op until wired.
    private func secondaryNavItem(icon: String, label: String) -> some View {
        SidebarNavItem(
            icon: icon,
            label: label,
            isActive: false,
            action: {}
        )
    }

    // MARK: Footer Avatar

    private var footerAvatar: some View {
        HStack(spacing: AppSpacing.sm) {
            Circle()
                .fill(Color.appSurfaceContainerHigh)
                .frame(width: 36, height: 36)
                .overlay {
                    Text("OC")
                        .font(.appLabel)
                        .tracking(0.55)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text("Ocean Chen")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Text("PERSONAL")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        }
    }
}

// MARK: - Preview

#Preview {
    @Previewable @State var selection: SidebarDestination = .dashboard

    SidebarView(selection: selection, onSelect: { selection = $0 })
        .frame(width: 240, height: 700)
}

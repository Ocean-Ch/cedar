import SwiftUI

// MARK: - Sidebar

struct SidebarView: View {
    @Binding var selection: SidebarDestination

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

            taperedBranchDivider
                .padding(.vertical, AppSpacing.md)
                .padding(.horizontal, AppSpacing.lg)

            // Secondary nav
            VStack(alignment: .leading, spacing: 2) {
                secondaryNavItem(icon: "gear", label: "Settings")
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
        VStack(alignment: .leading, spacing: 2) {
            Text("Cedar")
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appOnSurface)
            Text("THE LIVING LEDGER")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }

    // MARK: Nav Item

    @ViewBuilder
    private func navItem(_ destination: SidebarDestination) -> some View {
        let isActive = selection == destination

        Button {
            selection = destination
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: destination.icon)
                    .imageScale(.small)
                    .symbolVariant(.none)
                    .fontWeight(.thin)
                    .frame(width: 16)

                Text(destination.label.uppercased())
                    .font(.appLabel)
                    .tracking(0.55)
            }
            .foregroundStyle(
                isActive
                    ? Color.appOnSurface
                    : Color.appOnSurfaceVariant.opacity(0.7)
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, AppSpacing.lg)
            .padding(.vertical, AppSpacing.sm + 2)
            // Active indicator: 2pt primary bar on the right edge
            .overlay(alignment: .trailing) {
                if isActive {
                    Rectangle()
                        .fill(Color.appPrimary)
                        .frame(width: 2)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Secondary Nav Item (Settings, Help — no destination routing yet)

    private func secondaryNavItem(icon: String, label: String) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: icon)
                .imageScale(.small)
                .fontWeight(.thin)
                .frame(width: 16)

            Text(label.uppercased())
                .font(.appLabel)
                .tracking(0.55)
        }
        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm + 2)
        .buttonStyle(.plain)
    }

    // MARK: Tapered Branch Divider
    // docs/design-philosophy.md §5 — fades to transparent at both edges.

    private var taperedBranchDivider: some View {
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

    SidebarView(selection: $selection)
        .frame(width: 240, height: 700)
}

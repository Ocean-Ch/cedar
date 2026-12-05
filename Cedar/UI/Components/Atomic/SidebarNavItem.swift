import SwiftUI

// MARK: - SidebarNavItem
// Icon (SF Symbol, thin weight) + uppercase label.
// Inactive: onSurfaceVariant at 70% opacity.
// Active: right-edge 2pt primary bar, icon and label at full opacity.

struct SidebarNavItem: View {
    let icon: String
    let label: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: icon)
                    .imageScale(.small)
                    .symbolVariant(.none)
                    .fontWeight(.thin)
                    .frame(width: 16)

                Text(label.uppercased())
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
            // A plain-style button only hit-tests its drawn glyphs; the whole
            // row — padding and the space after the label — is the target.
            .contentShape(Rectangle())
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
}

// MARK: - Preview

#Preview("SidebarNavItem") {
    VStack(alignment: .leading, spacing: 2) {
        SidebarNavItem(icon: "square.grid.2x2", label: "Dashboard", isActive: true, action: {})
        SidebarNavItem(icon: "building.columns", label: "Accounts", isActive: false, action: {})
        SidebarNavItem(icon: "list.bullet.rectangle", label: "Transactions", isActive: false, action: {})
        SidebarNavItem(icon: "tag", label: "Categories", isActive: false, action: {})
    }
    .frame(width: 220)
    .padding(.vertical, AppSpacing.sm)
    .background(Color.appSurfaceContainerLow)
}

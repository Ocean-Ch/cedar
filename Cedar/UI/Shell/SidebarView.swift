import SwiftUI

// MARK: - Sidebar

struct SidebarView: View {
    let selection: SidebarDestination
    /// Fires on every nav item click — including the already-selected one —
    /// so the shell can pop an open drill-in even when the selection value
    /// itself won't change.
    let onSelect: (SidebarDestination) -> Void
    /// Drives the footer's sync status. Nil (previews) hides it.
    var bankSync: BankSyncCoordinator? = nil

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

            // Secondary nav. (Help returns when it has somewhere to go — a
            // nav item that does nothing reads as broken.)
            VStack(alignment: .leading, spacing: 2) {
                navItem(.settings)
            }

            Spacer()

            syncFooter
                .padding(.horizontal, AppSpacing.md)
                .padding(.bottom, AppSpacing.lg)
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


    // MARK: Footer — bank sync status
    // The corner premium apps keep live (Linear's workspace menu, Copilot's
    // sync state). Cedar is single-user and local, so there's no account to
    // switch — what the user wants at a glance is whether their banks are
    // current. Click to sync now; a connection needing attention sends them
    // to Settings, where it's fixed. Hidden until a bank is connected.

    @ViewBuilder
    private var syncFooter: some View {
        if let bankSync, !bankSync.connections.isEmpty {
            // Re-render each minute so "2 min ago" stays true.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let status = SyncStatusSummary(connections: bankSync.connections, now: context.date)
                Button {
                    if status.needsAttention {
                        onSelect(.settings)
                    } else if !status.isSyncing {
                        bankSync.syncAllConnections()
                    }
                } label: {
                    HStack(spacing: AppSpacing.sm) {
                        if status.isSyncing {
                            ProgressView().controlSize(.small)
                        } else {
                            Circle()
                                .fill(status.needsAttention ? Color.appWarning : Color.appPrimary.opacity(0.7))
                                .frame(width: 7, height: 7)
                        }
                        Text(status.label)
                            .font(.appCaption)
                            .foregroundStyle(Color.appOnSurfaceVariant)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if !status.isSyncing && !status.needsAttention {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .imageScale(.small)
                                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))
                        }
                    }
                    .padding(.horizontal, AppSpacing.sm)
                    .padding(.vertical, AppSpacing.sm)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(status.help)
            }
        }
    }
}

/// What the sidebar footer says about the user's bank connections.
struct SyncStatusSummary {
    let isSyncing: Bool
    let needsAttention: Bool
    let label: String
    let help: String

    init(connections: [PlaidConnection], now: Date) {
        isSyncing = connections.contains { $0.syncStatus == .syncing }
        let failing = connections.filter { $0.syncStatus == .error || $0.lastErrorMessage != nil }
        needsAttention = !isSyncing && !failing.isEmpty
        if isSyncing {
            label = "Syncing…"
            help = "Pulling the latest from your banks."
        } else if let first = failing.first {
            label = failing.count == 1
                ? "\(first.institutionName) needs attention"
                : "\(failing.count) banks need attention"
            help = "Open Settings to fix the connection."
        } else if let last = connections.compactMap(\.lastSyncedAt).max() {
            let ago = now.timeIntervalSince(last) < 60
                ? "just now"
                : last.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
            label = "Synced \(ago)"
            help = "Sync all banks now."
        } else {
            label = "Not synced yet"
            help = "Sync all banks now."
        }
    }
}

// MARK: - Preview

#Preview {
    @Previewable @State var selection: SidebarDestination = .dashboard

    SidebarView(selection: selection, onSelect: { selection = $0 })
        .frame(width: 240, height: 700)
}

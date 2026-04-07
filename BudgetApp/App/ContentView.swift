import SwiftUI

// MARK: - Navigation Destinations

enum SidebarDestination: String, CaseIterable, Hashable {
    case dashboard    = "dashboard"
    case accounts     = "accounts"
    case transactions = "transactions"
    case categories   = "categories"

    var label: String {
        switch self {
        case .dashboard:    "Dashboard"
        case .accounts:     "Accounts"
        case .transactions: "Transactions"
        case .categories:   "Categories"
        }
    }

    var icon: String {
        switch self {
        case .dashboard:    "square.grid.2x2"
        case .accounts:     "building.columns"
        case .transactions: "list.bullet.rectangle"
        case .categories:   "tag"
        }
    }
}

// MARK: - App Shell

struct ContentView: View {
    @State private var selection: SidebarDestination = .dashboard
    @State private var showNewTransaction = false

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selection)
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            detailView(for: selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.appSurface)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showNewTransaction = true
                        } label: {
                            Text("+ New Transaction")
                                .font(.appBody)
                                .foregroundStyle(Color.appOnPrimary)
                                .padding(.horizontal, AppSpacing.md)
                                .padding(.vertical, AppSpacing.sm)
                                .background(Color.appPrimaryGradient)
                                .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
                        }
                        .buttonStyle(.plain)
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $showNewTransaction) {
            // Placeholder — replaced in Step 1B-iv with NewTransactionView
            Text("New Transaction")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)
                .frame(width: 600, height: 400)
        }
    }

    @ViewBuilder
    private func detailView(for destination: SidebarDestination) -> some View {
        switch destination {
        case .dashboard:
            // Replaced in Step 1B-iv with DashboardView()
            placeholderView(for: destination)
        case .accounts:
            placeholderView(for: destination)
        case .transactions:
            placeholderView(for: destination)
        case .categories:
            placeholderView(for: destination)
        }
    }

    private func placeholderView(for destination: SidebarDestination) -> some View {
        VStack(spacing: AppSpacing.md) {
            Text(destination.label)
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)
            Text("Content coming in Step 1B-iv")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Preview

#Preview {
    ContentView()
        .frame(width: 1100, height: 700)
}

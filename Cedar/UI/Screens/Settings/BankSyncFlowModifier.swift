import SwiftUI

// MARK: - BankSyncFlowModifier
// Hosts the entire BankSyncCoordinator-driven flow — credentials → Link →
// mapping sheets, plus the Disconnect and per-account Unlink confirmation
// alerts and the inline error surface. Any screen that lets the user drive
// the shared coordinator (Settings' Bank Sync card, the Accounts screen's
// "Connect Bank" entry and per-account badge) applies this modifier so the
// sheets present from whichever screen is on-screen.
//
// The coordinator is a single container-owned instance, and only one detail
// screen is in the view tree at a time (sidebar navigation swaps content),
// so attaching this on multiple screens never double-presents — only the
// visible screen's modifier reacts to `phase`.

struct BankSyncFlowModifier: ViewModifier {
    let coordinator: BankSyncCoordinator

    func body(content: Content) -> some View {
        content
            // Bank Sync flow sheets are driven by coordinator.phase. Each
            // condition isolates one phase so only the relevant sheet binds.
            .sheet(isPresented: credentialsBinding) {
                PlaidCredentialsSheet(coordinator: coordinator)
            }
            .sheet(isPresented: linkBinding) {
                if case .presentingLink(let token) = coordinator.phase {
                    PlaidLinkSheet(
                        linkToken: token,
                        onSuccess: { coordinator.handleLinkSuccess($0) },
                        onExit: { coordinator.handleLinkExit($0) }
                    )
                }
            }
            .sheet(isPresented: mappingBinding) {
                if case .mappingAccounts(let payload) = coordinator.phase {
                    PlaidAccountMappingHost(coordinator: coordinator, payload: payload)
                }
            }
            .sheet(isPresented: oauthSetupBinding) {
                PlaidOAuthSetupSheet()
            }
            .alert(
                "Disconnect \(coordinator.pendingDisconnect?.institutionName ?? "")?",
                isPresented: disconnectBinding
            ) {
                Button("Disconnect", role: .destructive) { coordinator.confirmDisconnect() }
                Button("Cancel", role: .cancel) { coordinator.cancelDisconnect() }
            } message: {
                Text("Your existing transactions will not be deleted. Future syncs from this institution will stop.")
            }
            .alert(
                "Unlink \(coordinator.pendingUnlink?.plaidAccountName ?? "account")?",
                isPresented: unlinkBinding
            ) {
                Button("Unlink", role: .destructive) { coordinator.confirmUnlink() }
                Button("Cancel", role: .cancel) { coordinator.cancelUnlink() }
            } message: {
                Text("Cedar will stop importing this account. Its existing transactions stay as a manual account; the rest of the institution keeps syncing.")
            }
    }

    // MARK: - Phase bindings

    private var credentialsBinding: Binding<Bool> {
        Binding(
            get: { coordinator.phase == .enteringCredentials },
            set: { newValue in
                if !newValue, coordinator.phase == .enteringCredentials {
                    coordinator.cancelCredentials()
                }
            }
        )
    }

    private var linkBinding: Binding<Bool> {
        Binding(
            get: {
                if case .presentingLink = coordinator.phase { return true }
                return false
            },
            set: { newValue in
                if !newValue, case .presentingLink = coordinator.phase {
                    coordinator.cancelLink()
                }
            }
        )
    }

    private var mappingBinding: Binding<Bool> {
        Binding(
            get: {
                if case .mappingAccounts = coordinator.phase { return true }
                return false
            },
            set: { newValue in
                if !newValue, case .mappingAccounts = coordinator.phase {
                    coordinator.handleMappingCancelled()
                }
            }
        )
    }

    private var oauthSetupBinding: Binding<Bool> {
        Binding(
            get: { coordinator.isShowingOAuthSetup },
            set: { newValue in if !newValue { coordinator.dismissOAuthSetup() } }
        )
    }

    private var disconnectBinding: Binding<Bool> {
        Binding(
            get: { coordinator.pendingDisconnect != nil },
            set: { newValue in if !newValue { coordinator.cancelDisconnect() } }
        )
    }

    private var unlinkBinding: Binding<Bool> {
        Binding(
            get: { coordinator.pendingUnlink != nil },
            set: { newValue in if !newValue { coordinator.cancelUnlink() } }
        )
    }
}

extension View {
    /// Hosts the shared Bank Sync flow (credentials/Link/mapping sheets +
    /// disconnect/unlink alerts) for the given coordinator.
    func bankSyncFlow(coordinator: BankSyncCoordinator) -> some View {
        modifier(BankSyncFlowModifier(coordinator: coordinator))
    }

    /// Same, but a no-op when the coordinator is absent (e.g. SwiftUI
    /// previews that build a view model without a Plaid coordinator).
    @ViewBuilder
    func bankSyncFlowIfAvailable(_ coordinator: BankSyncCoordinator?) -> some View {
        if let coordinator {
            modifier(BankSyncFlowModifier(coordinator: coordinator))
        } else {
            self
        }
    }
}

// MARK: - Mapping host
// Bridges the coordinator's mapping payload into the screen's VM and catches
// its `didSave` so the coordinator can hand off to the initial sync step.

struct PlaidAccountMappingHost: View {
    let coordinator: BankSyncCoordinator
    let payload: BankSyncCoordinator.MappingPayload
    @State private var viewModel: PlaidAccountMappingViewModel

    init(coordinator: BankSyncCoordinator, payload: BankSyncCoordinator.MappingPayload) {
        self.coordinator = coordinator
        self.payload = payload
        _viewModel = State(initialValue: coordinator.makeMappingViewModel(payload: payload))
    }

    var body: some View {
        PlaidAccountMappingView(viewModel: viewModel)
            .onChange(of: viewModel.didSave) { _, saved in
                if saved {
                    coordinator.handleMappingSaved(
                        connectionId: payload.connectionId,
                        createdAccounts: viewModel.output?.createdAccounts ?? []
                    )
                }
            }
    }
}

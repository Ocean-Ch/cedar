import SwiftUI
import AppKit

// MARK: - PlaidCredentialsSheet
// Flow A's first step. The user pastes their personal Plaid `client_id`
// and `secret`, links out to the Plaid dashboard for context, and tap
// "Save & Continue" to advance to Link.
//
// Owns no business state of its own — credentials live in the coordinator
// so saving them blocks Link launch on completion.

struct PlaidCredentialsSheet: View {

    @Bindable var coordinator: BankSyncCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        FormSheet(
            title: "Plaid Credentials",
            size: .standard,
            isSaving: coordinator.isSavingCredentials,
            errorMessage: coordinator.errorMessage,
            primaryLabel: "Save & Connect",
            primaryAction: { coordinator.saveCredentialsAndContinue() },
            didSave: false
        ) {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                helperBlurb
                FormField(label: "Client ID") {
                    TextField(
                        clientIDPlaceholder,
                        text: $coordinator.clientIDInput
                    )
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled(true)
                }
                FormField(label: "Secret") {
                    SecureField(secretPlaceholder, text: $coordinator.secretInput)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                        .textFieldStyle(.plain)
                }
                dashboardLink
            }
        }
        .tint(Color.appPrimary)
    }

    private var helperBlurb: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("Cedar talks to Plaid directly from this Mac — your keys never leave the device or sync to a server. Both fields are stored in iCloud Keychain.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            if coordinator.hasCredentials {
                Text("Saved credentials are already on file. Leave both fields blank to use them, or type new values to replace.")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var clientIDPlaceholder: String {
        coordinator.hasCredentials ? "Saved — type to replace" : "e.g. 5f8c8a92e1..."
    }

    private var secretPlaceholder: String {
        coordinator.hasCredentials ? "Saved — type to replace" : "Plaid secret"
    }

    private var dashboardLink: some View {
        HStack(spacing: AppSpacing.xs) {
            Image(systemName: "arrow.up.right.square")
                .imageScale(.small)
                .foregroundStyle(Color.appOnSurfaceVariant)
            Button("Open Plaid Dashboard") {
                if let url = URL(string: "https://dashboard.plaid.com/developers/keys") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.plain)
            .appLabelStyle()
            .foregroundStyle(Color.appPrimary)
        }
    }
}

import SwiftUI
import AppKit

// MARK: - PlaidOAuthSetupSheet
// One-time onboarding guide for OAuth banks. Credential banks (e.g. TD) work
// out of the box because the user types their login straight into Plaid Link.
// OAuth banks (Chase, Capital One, …) bounce the user to the bank's own site
// and redirect back to a Plaid-hosted URI — which Plaid only honours once the
// developer has whitelisted it in their dashboard.
//
// This sheet explains that distinction, hands over the exact URI to copy, and
// links straight to the dashboard page where it gets registered. It is
// auxiliary to the linear connect flow — surfaced from the Bank Sync error
// state or proactively from the empty state.

struct PlaidOAuthSetupSheet: View {

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    intro
                    CopyableCodeBlock(
                        value: PlaidOAuth.redirectURI,
                        label: "Redirect URI"
                    )
                    steps
                    footnote
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.vertical, AppSpacing.lg)
            }
            footer
        }
        .frame(minWidth: 480, idealWidth: 540, minHeight: 560, idealHeight: 640)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .tint(Color.appPrimary)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("Connect OAuth Banks")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .imageScale(.medium)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.top, AppSpacing.lg)
        .padding(.bottom, AppSpacing.md)
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Some banks — like Chase — sign you in on their own website instead of inside Cedar. For these, Plaid needs one extra setup step the first time.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            Text("Add the redirect URI below to your Plaid dashboard. You only do this once — it then works for every OAuth bank.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Steps

    private var steps: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Register it in Plaid")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            numberedStep(1, "Open your Plaid dashboard and go to Team Settings → API.")
            numberedStep(2, "Find the Allowed redirect URIs section.")
            numberedStep(3, "Click Add URI and paste the redirect URI above.")
            numberedStep(4, "Save changes, then return to Cedar and connect your bank again.")
        }
    }

    private func numberedStep(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Text("\(number)")
                .font(.appLabel)
                .foregroundStyle(Color.appOnPrimary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.appPrimary))

            Text(text)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Footnote

    private var footnote: some View {
        Text("No code changes are needed — this lives entirely in your Plaid account, so it takes effect the moment you save.")
            .appLabelStyle()
            .foregroundStyle(Color.appOnSurfaceVariant)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, AppSpacing.xs)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: AppSpacing.md) {
            Spacer(minLength: 0)
            Button("Done") {
                dismiss()
            }
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .buttonStyle(.plain)

            AppButton(label: "Open Plaid Dashboard", variant: .primary) {
                if let url = URL(string: PlaidOAuth.dashboardURL) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.vertical, AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.3))
                .frame(height: 1)
        }
    }
}

// MARK: - Preview

#Preview("PlaidOAuthSetupSheet") {
    PlaidOAuthSetupSheet()
}

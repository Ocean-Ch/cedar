import SwiftUI

// MARK: - PlaidSetupSheet
// One-time onboarding guide for connecting Cedar to Plaid. Cedar uses a
// bring-your-own-keys model: the user brings their own free Plaid account and
// pastes its API keys into Cedar (PlaidCredentialsSheet). This sheet walks
// through that at a high level — create an account, get Production keys, paste
// them in — and links to the relevant dashboard pages. It's auxiliary to the
// connect flow, surfaced proactively from the Bank Sync empty state.

struct PlaidSetupSheet: View {

    @Environment(\.dismiss) private var dismiss

    // Dashboard destinations. Kept local (not in PlaidOAuth) since the copy and
    // its links are this sheet's concern only.
    private let signupURL = "https://dashboard.plaid.com/signup"

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    intro
                    steps
                    oauthNote
                    footnote
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.vertical, AppSpacing.lg)
            }
            footer
        }
        // Desktop modal sizing only — on iPhone the sheet fills the screen.
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 540, minHeight: 560, idealHeight: 640)
        #endif
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .tint(Color.appPrimary)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("Set Up Plaid")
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
        Text(
            "Cedar connects to your banks through Plaid, using your own free Plaid account. It's a one-time setup — after this, adding a bank takes seconds."
        )
        .font(.appBody)
        .foregroundStyle(Color.appOnSurfaceVariant)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Steps

    private var steps: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Four steps")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            numberedStep(
                1,
                "Create a free account at the [Plaid dashboard](https://dashboard.plaid.com/signup) — when asked how you'll use Plaid, choose **Personal use**."
            )
            numberedStep(
                2,
                "Complete the quick [**Trial plan** application](https://dashboard.plaid.com/trial-plan). It's auto-approved for most people and connects to real banks — Chase included — for up to **10 live connections**, with no full Production review."
            )
            numberedStep(
                3,
                "Open [API Keys](https://dashboard.plaid.com/developers/keys) and copy your **client ID** and **Production secret** — the Trial runs on Production, so don't grab the Sandbox key."
            )
            numberedStep(
                4, "Back in Cedar, choose **Set Up Bank Sync** and paste them in. That's it.")
        }
    }

    private func numberedStep(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Text("\(number)")
                .font(.appLabel)
                .foregroundStyle(Color.appOnPrimary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.appPrimary))

            // LocalizedStringKey renders the inline markdown links + bold.
            Text(text)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: OAuth note

    private var oauthNote: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: "lock.shield")
                .imageScale(.medium)
                .foregroundStyle(Color.appPrimary)
                .frame(width: 22)
            Text(
                "Banks like Chase or Capital One sign you in on their own website in a secure browser window — nothing extra to set up. Chase can take Plaid a little while to enable on a brand-new account."
            )
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Footnote

    private var footnote: some View {
        Text(
            "Sandbox keys are for testing with fake data only — use your Production keys for real accounts."
        )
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
                if let url = URL(string: signupURL) {
                    Platform.open(url)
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

#Preview("PlaidSetupSheet") {
    PlaidSetupSheet()
}

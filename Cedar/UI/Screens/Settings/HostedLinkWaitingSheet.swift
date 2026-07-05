import SwiftUI

// MARK: - HostedLinkWaitingSheet
// Shown while a Hosted Link session runs in the user's browser. Cedar can't
// observe the browser directly, so it polls /link/token/get: on appear, every
// few seconds, whenever Cedar regains focus (the moment the user switches back
// from Safari), and on demand via "Check Now". When the poll yields a public
// token the coordinator advances the phase and this sheet dismisses itself.

struct HostedLinkWaitingSheet: View {

    @Bindable var coordinator: BankSyncCoordinator
    @Environment(\.dismiss) private var dismiss

    /// Backstop poll so completion is caught even if Cedar never lost focus.
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            content
            footer
        }
        // Desktop modal sizing only — on iPhone the sheet fills the screen.
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 360, idealHeight: 400)
        #endif
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .tint(Color.appPrimary)
        .onAppear { coordinator.pollHostedCompletion() }
        .onReceive(tick) { _ in coordinator.pollHostedCompletion() }
        .onReceive(NotificationCenter.default.publisher(for: Platform.didBecomeActiveNotification)) { _ in
            coordinator.pollHostedCompletion()
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("Connect Bank")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)
            Spacer()
            Button {
                coordinator.cancelHostedLink()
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

    // MARK: Content

    private var content: some View {
        VStack(spacing: AppSpacing.lg) {
            Spacer()
            Image(systemName: "safari")
                .font(.system(size: 44, weight: .thin))
                .foregroundStyle(Color.appPrimary)

            VStack(spacing: AppSpacing.sm) {
                Text("Continue in your browser")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appOnSurface)
                Text("Cedar opened Plaid in Safari. Finish connecting your bank there, then come back — Cedar picks up automatically.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 360)
            }

            HStack(spacing: AppSpacing.xs) {
                ProgressView().controlSize(.small)
                Text(coordinator.isCheckingHostedCompletion ? "Checking…" : "Waiting for the connection to finish…")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            Spacer()
        }
        .padding(.horizontal, AppSpacing.xl)
        .frame(maxWidth: .infinity)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: AppSpacing.md) {
            Spacer(minLength: 0)
            Button("Cancel") {
                coordinator.cancelHostedLink()
                dismiss()
            }
            .font(.appBody)
            .foregroundStyle(Color.appOnSurfaceVariant)
            .buttonStyle(.plain)

            AppButton(label: "Check Now", variant: .primary) {
                coordinator.pollHostedCompletion()
            }
            .disabled(coordinator.isCheckingHostedCompletion)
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

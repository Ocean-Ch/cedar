import SwiftUI

// MARK: - SyncOfferCard
// The dashboard's one-tap way to turn sync on, on both the Mac and the phone.
// It shows only while sync is off and `CloudSyncCoordinator.offer` names
// something worth a tap:
//   • a device with a ledger and no sync key yet: start syncing it;
//   • an empty device whose iCloud Keychain already brought a key: use the
//     ledger the other device syncs;
//   • a device with a ledger of its own and that key: use the synced ledger
//     instead, after confirming, since it replaces this device's;
//   • an empty device with no key yet, while Cedar looks set up on another
//     device: a hint pointing there, with nothing to tap but "Not Now". It
//     turns into "Use It" by itself once the key arrives.
// Nothing leaves the device until the tap. "Not Now" hides it for good on
// this device; Settings → Sync keeps every option.

struct SyncOfferCard: View {
    let sync: CloudSyncCoordinator
    @State private var confirmReplace = false

    var body: some View {
        if let offer = sync.offer {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AppSpacing.md) {
                    icon
                    message(offer)
                    Spacer(minLength: AppSpacing.md)
                    buttons(offer)
                }
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    HStack(alignment: .top, spacing: AppSpacing.md) {
                        icon
                        message(offer)
                    }
                    buttons(offer)
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.vertical, AppSpacing.md)
            .background(Color.appSurfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
            .alert("Replace this device's ledger?", isPresented: $confirmReplace) {
                Button("Replace", role: .destructive) { sync.acceptOffer() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Everything on this device — accounts, transactions, rules, budgets — is replaced with the synced ledger. Bank connections come back with it.")
            }
        }
    }

    private var icon: some View {
        Image(systemName: "arrow.triangle.2.circlepath")
            .imageScale(.medium)
            .fontWeight(.thin)
            .foregroundStyle(Color.appPrimary)
    }

    private func message(_ offer: CloudSyncCoordinator.Offer) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title(offer))
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
            if let error = sync.errorMessage {
                Text(error)
                    .appCaptionStyle()
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(detail(offer))
                    .appCaptionStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func buttons(_ offer: CloudSyncCoordinator.Offer) -> some View {
        HStack(spacing: AppSpacing.md) {
            if let accept = accept(offer) {
                PillButton(icon: nil, label: sync.isWorking ? "Turning On…" : accept, style: .primary) {
                    if offer == .replaceWithSyncedLedger {
                        confirmReplace = true
                    } else {
                        sync.acceptOffer()
                    }
                }
                .disabled(sync.isWorking)
            }
            Button("Not Now") { sync.dismissOffer() }
                .buttonStyle(.plain)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .disabled(sync.isWorking)
        }
        .fixedSize()
    }

    private func title(_ offer: CloudSyncCoordinator.Offer) -> String {
        switch offer {
        case .turnOn: "Use this ledger on your other devices too"
        case .useSyncedLedger: "Your ledger from your other device is ready"
        case .replaceWithSyncedLedger: "Your other device syncs its ledger"
        case .setUpElsewhere: "Using Cedar on another device?"
        }
    }

    private func detail(_ offer: CloudSyncCoordinator.Offer) -> String {
        switch offer {
        case .turnOn:
            "Sync keeps your Mac and iPhone the same. It's encrypted on this device first, so the sync server can't read it."
        case .useSyncedLedger:
            "Use it here to bring over your accounts, transactions and rules. Each device still fetches from your banks itself."
        case .replaceWithSyncedLedger:
            "Use it here too, so both stay the same from now on. It replaces this device's ledger."
        case .setUpElsewhere:
            "Turn on sync there, from its dashboard or Settings → Sync. Your ledger will show up here a minute or so later."
        }
    }

    /// The main button's label; nil for the hint, where the step happens on
    /// the other device.
    private func accept(_ offer: CloudSyncCoordinator.Offer) -> String? {
        switch offer {
        case .turnOn: "Turn On Sync"
        case .useSyncedLedger, .replaceWithSyncedLedger: "Use It"
        case .setUpElsewhere: nil
        }
    }
}

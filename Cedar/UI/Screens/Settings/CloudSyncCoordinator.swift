import Foundation
import Observation

/// Owns ledger sync for the running app: whether it is on, the engine, and
/// the status the Settings section shows. Shared by both shells so they can
/// reload their screens when rows arrive from another device.
///
/// Turning sync on is a one-time choice of whose ledger wins. The first
/// device sends its ledger up; every other device replaces its own with the
/// synced one. Merging two independent ledgers row by row isn't attempted.
/// See docs/sync.md, "Turning sync on".
@MainActor
@Observable
final class CloudSyncCoordinator {

    private static let enabledKey = "enabled"

    private(set) var isEnabled = false
    private(set) var isWorking = false
    private(set) var lastSyncedAt: Date?
    private(set) var errorMessage: String?
    /// Another device replaced the synced ledger: offer to follow it.
    private(set) var needsRejoin = false
    /// Bumped whenever rows from other devices land, so screens reload.
    private(set) var appliedGeneration = 0
    /// The nudge the dashboard shows while sync is off, if any.
    private(set) var offer: Offer?

    private let store: SyncStoreProtocol
    private let ledger: String
    private let credentials: SyncCredentialStore
    private let serverOverride: URL?
    private let sharedServer: URL
    private var engine: LedgerSyncEngine?
    private var checkingOffer = false

    init(
        store: SyncStoreProtocol,
        ledger: String,
        serverOverride: URL? = PlaidEnvironment.syncServerOverride,
        sharedServer: URL = PlaidEnvironment.sharedSyncServer
    ) {
        self.store = store
        self.ledger = ledger
        self.serverOverride = serverOverride
        self.sharedServer = sharedServer
        self.credentials = SyncCredentialStore(account: serverOverride == nil ? "ledger" : "ledger-debug-override")
        self.isEnabled = ((try? store.loadState(key: Self.enabledKey)) ?? nil) != nil
    }

    /// The server this device syncs through: the one its key was first used
    /// with, else the shared one everyone starts on.
    var server: URL {
        serverOverride ?? ((try? credentials.load()) ?? nil)?.serverURL ?? sharedServer
    }

    // MARK: - Lifecycle

    /// Called at launch. Starts the engine if sync was turned on before;
    /// otherwise looks for something to offer.
    func resumeIfEnabled() {
        guard isEnabled else { return refreshOffer() }
        guard engine == nil else { return }
        startEngine()
    }

    /// Called when the app returns to the foreground.
    func syncIfEnabled() {
        guard isEnabled else { return refreshOffer() }
        syncNow()
    }

    // MARK: - Offers

    /// A one-tap way to turn sync on, shown on the dashboard. Sync stays off
    /// until someone taps it (docs/sync.md, "Turning sync on").
    enum Offer: String, Equatable, Sendable {
        /// This device has a ledger and there's no sync key yet.
        case turnOn
        /// This device is empty, and another device already syncs a ledger.
        case useSyncedLedger
        /// This device has a ledger of its own, and another device already
        /// syncs one. Taking the synced one replaces this device's, so the
        /// card confirms first.
        case replaceWithSyncedLedger
    }

    /// Which offer fits. An empty device with no key yet gets none: it's
    /// probably a second device whose key is still on its way through the
    /// iCloud Keychain, and starting a new ledger there would replace the key
    /// the first device uses.
    nonisolated static func offer(hasLedger: Bool, hasKey: Bool, syncedLedgerExists: Bool) -> Offer? {
        switch (hasLedger, hasKey) {
        case (true, false): return .turnOn
        case (false, true): return syncedLedgerExists ? .useSyncedLedger : nil
        case (true, true): return syncedLedgerExists ? .replaceWithSyncedLedger : nil
        case (false, false): return nil
        }
    }

    func acceptOffer() {
        switch offer {
        case .turnOn:
            // The key may have arrived from another device since the card
            // appeared. Starting with this device then would replace the
            // ledger that device syncs, so look again instead.
            if ((try? credentials.load()) ?? nil) != nil {
                offer = nil
                refreshOffer()
                return
            }
            turnOnWithThisDevice()
        case .useSyncedLedger, .replaceWithSyncedLedger:
            turnOnWithSyncedLedger()
        case nil:
            break
        }
    }

    /// "Not Now": this device doesn't offer again. Settings still has it all.
    func dismissOffer() {
        UserDefaults.standard.set(true, forKey: offerDismissedKey)
        offer = nil
    }

    private var offerDismissedKey: String { "cedar.sync.offerDismissed.\(ledger)" }

    /// Works out the offer quietly: a failed check just shows nothing.
    private func refreshOffer() {
        guard !isEnabled, !isWorking, !checkingOffer else { return }
        guard !UserDefaults.standard.bool(forKey: offerDismissedKey) else {
            offer = nil
            return
        }
        checkingOffer = true
        Task {
            defer { checkingOffer = false }
            guard let hasLedger = try? store.hasLedgerData() else { return }
            let saved = (try? credentials.load()) ?? nil
            var syncedLedgerExists = false
            if let saved {
                let transport = makeTransport(server: saved.serverURL, secret: saved.secret)
                syncedLedgerExists = ((try? await transport.epoch(ledger: ledger)) ?? nil) != nil
            }
            guard !isEnabled else { return }
            offer = Self.offer(hasLedger: hasLedger, hasKey: saved != nil, syncedLedgerExists: syncedLedgerExists)
        }
    }

    // MARK: - User actions

    /// First device: this ledger becomes the synced one, replacing whatever
    /// the server held.
    func turnOnWithThisDevice() {
        perform { [self] in
            let saved = try credentials.load()
            let server = serverOverride ?? saved?.serverURL ?? sharedServer
            let secret = saved?.secret ?? SyncKeys.newSecret()
            // Keep the key before the server learns it, so a space is never
            // made for a key no device has.
            try credentials.save(SyncCredentials(serverURL: server, secret: secret))
            let transport = makeTransport(server: server, secret: secret)
            try await transport.claim()
            let epoch = try await transport.reset(ledger: ledger)

            await stopEngine()
            try store.forgetSyncState()
            try store.enqueueAll()
            try store.saveState(Data(epoch.utf8), key: LedgerSyncEngine.epochKey)
            try store.saveState(Data([1]), key: Self.enabledKey)
            isEnabled = true
            offer = nil
            startEngine()
        }
    }

    /// Any other device: replace this ledger with the synced one.
    func turnOnWithSyncedLedger() {
        perform { [self] in
            guard let saved = try credentials.load() else {
                throw AppError.validationFailed(
                    "This device doesn't have the sync key yet. Turn sync on with “Start with This Device” on the device whose ledger you want to keep. If you just did, give the iCloud Keychain a minute to bring the key here.")
            }
            let transport = makeTransport(server: saved.serverURL, secret: saved.secret)
            guard let epoch = try await transport.epoch(ledger: ledger) else {
                throw SyncTransportError.noLedger
            }

            await stopEngine()
            try store.resetForAdoption()
            try store.saveState(Data(epoch.utf8), key: LedgerSyncEngine.epochKey)
            try store.saveState(Data([1]), key: Self.enabledKey)
            isEnabled = true
            offer = nil
            appliedGeneration += 1
            startEngine()
        }
    }

    /// Also stops the dashboard offering sync again on this device: turning
    /// it off was a choice.
    func turnOff() {
        UserDefaults.standard.set(true, forKey: offerDismissedKey)
        offer = nil
        let engine = self.engine
        self.engine = nil
        Task { await engine?.stop() }
        try? store.forgetSyncState()
        isEnabled = false
        isWorking = false
        needsRejoin = false
        lastSyncedAt = nil
        errorMessage = nil
    }

    func syncNow() {
        guard let engine else {
            if isEnabled { startEngine() }
            return
        }
        isWorking = true
        Task {
            await engine.syncNow()
            isWorking = false
        }
    }

    // MARK: - Engine

    private func startEngine() {
        let saved: SyncCredentials?
        do {
            saved = try credentials.load()
        } catch {
            errorMessage = LedgerSyncEngine.describe(error)
            return
        }
        guard let saved else {
            errorMessage = "This device doesn't have the sync key. Check that iCloud Keychain is on, or turn sync off and on again."
            return
        }
        let server = serverOverride ?? saved.serverURL
        let engine = LedgerSyncEngine(
            store: store,
            transport: makeTransport(server: server, secret: saved.secret),
            keys: SyncKeys(secret: saved.secret, ledger: ledger),
            ledger: ledger,
            onApplied: { [weak self] _ in
                Task { @MainActor in self?.appliedGeneration += 1 }
            },
            onStatus: { [weak self] status in
                Task { @MainActor in self?.update(status) }
            })
        self.engine = engine
        errorMessage = nil
        needsRejoin = false
        isWorking = true
        Task {
            await engine.start()
            await engine.syncNow()
            isWorking = false
        }
    }

    private func stopEngine() async {
        let engine = self.engine
        self.engine = nil
        await engine?.stop()
    }

    private func makeTransport(server: URL, secret: Data) -> SyncTransport {
        HTTPSyncTransport(
            baseURL: serverOverride ?? server,
            authToken: SyncKeys(secret: secret, ledger: ledger).authToken)
    }

    /// Runs a turn-on step, showing progress and any failure.
    private func perform(_ body: @escaping @MainActor () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await body()
            } catch {
                errorMessage = LedgerSyncEngine.describe(error)
                isWorking = false
                return
            }
            // Started: the engine's first sync clears `isWorking` when done.
            if engine == nil { isWorking = false }
        }
    }

    private func update(_ status: LedgerSyncEngine.Status) {
        if let last = status.lastSyncedAt { lastSyncedAt = last }
        errorMessage = status.lastError
        needsRejoin = status.replacedElsewhere
    }
}

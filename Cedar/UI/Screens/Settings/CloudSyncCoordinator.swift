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
    /// The server address the first device enters. Later devices get it,
    /// with the key, from the iCloud Keychain.
    var serverAddress: String

    private let store: SyncStoreProtocol
    private let ledger: String
    private let credentials: SyncCredentialStore
    private let serverOverride: URL?
    private var engine: LedgerSyncEngine?

    init(store: SyncStoreProtocol, ledger: String, serverOverride: URL? = PlaidEnvironment.syncServerOverride) {
        self.store = store
        self.ledger = ledger
        self.serverOverride = serverOverride
        self.credentials = SyncCredentialStore(account: serverOverride == nil ? "ledger" : "ledger-debug-override")
        self.isEnabled = ((try? store.loadState(key: Self.enabledKey)) ?? nil) != nil
        self.serverAddress = serverOverride?.absoluteString
            ?? ((try? credentials.load()) ?? nil)?.serverURL.absoluteString
            ?? ""
    }

    /// Whether `serverAddress` is something the buttons can use.
    var hasServerAddress: Bool { Self.parseServer(serverAddress) != nil }

    // MARK: - Lifecycle

    /// Called at launch. Starts the engine if sync was turned on before.
    func resumeIfEnabled() {
        guard isEnabled, engine == nil else { return }
        startEngine()
    }

    /// Called when the app returns to the foreground.
    func syncIfEnabled() {
        guard isEnabled else { return }
        syncNow()
    }

    // MARK: - User actions

    /// First device: this ledger becomes the synced one, replacing whatever
    /// the server held.
    func turnOnWithThisDevice() {
        perform { [self] in
            let saved = try credentials.load()
            guard let server = Self.parseServer(serverAddress) ?? saved?.serverURL else {
                throw AppError.validationFailed("Enter your sync server's address first.")
            }
            let secret = saved?.secret ?? SyncKeys.newSecret()
            // Keep the key before the server learns it: a claim made with a
            // key that then failed to save would lock the server for good.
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
            appliedGeneration += 1
            startEngine()
        }
    }

    func turnOff() {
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

    /// An `https` address, or plain `http` to this machine (a local server).
    nonisolated static func parseServer(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host, !host.isEmpty else { return nil }
        switch url.scheme {
        case "https": return url
        case "http" where host == "127.0.0.1" || host == "localhost": return url
        default: return nil
        }
    }
}

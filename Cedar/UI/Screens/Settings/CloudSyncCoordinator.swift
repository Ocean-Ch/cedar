import Foundation
import Observation

/// Owns iCloud sync for the running app: whether it is on, the engine, and
/// the status the Settings section shows. Shared by both shells so they can
/// reload their screens when rows arrive from another device.
///
/// Turning sync on is a one-time choice of whose ledger wins. The first
/// device sends its ledger up; every other device replaces its own with
/// iCloud's. Merging two independent ledgers row by row isn't attempted —
/// see docs/sync.md, "First run on a device".
@MainActor
@Observable
final class CloudSyncCoordinator {

    static let containerIdentifier = "iCloud.com.oceanchen.Cedar"
    private static let enabledKey = "enabled"

    private(set) var isEnabled = false
    private(set) var isWorking = false
    private(set) var lastSyncedAt: Date?
    private(set) var errorMessage: String?
    /// Bumped whenever rows from iCloud land, so screens reload.
    private(set) var appliedGeneration = 0

    private let store: SyncStoreProtocol
    private let zoneName: String
    private var engine: CloudSyncEngine?

    init(store: SyncStoreProtocol, zoneName: String) {
        self.store = store
        self.zoneName = zoneName
        self.isEnabled = ((try? store.loadState(key: Self.enabledKey)) ?? nil) != nil
    }

    // MARK: - Lifecycle

    /// Called at launch. Starts the engine if sync was turned on before.
    func resumeIfEnabled() {
        guard isEnabled, engine == nil else { return }
        Platform.registerForRemoteNotifications()
        startEngine(thenSync: true)
    }

    /// Called when the app returns to the foreground.
    func syncIfEnabled() {
        guard isEnabled else { return }
        syncNow()
    }

    // MARK: - User actions

    /// First device: this ledger becomes the one in iCloud.
    func turnOnWithThisDevice() {
        do {
            try store.forgetSyncState()
            try store.enqueueAll()
            try store.saveState(Data([1]), key: Self.enabledKey)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        isEnabled = true
        Platform.registerForRemoteNotifications()
        startEngine(thenSync: true)
    }

    /// Any other device: replace this ledger with the one in iCloud.
    func turnOnWithICloudLedger() {
        do {
            try store.resetForAdoption()
            try store.saveState(Data([1]), key: Self.enabledKey)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        isEnabled = true
        appliedGeneration += 1
        Platform.registerForRemoteNotifications()
        startEngine(thenSync: true)
    }

    func turnOff() {
        let engine = self.engine
        self.engine = nil
        Task { await engine?.stop() }
        try? store.forgetSyncState()
        isEnabled = false
        isWorking = false
        lastSyncedAt = nil
        errorMessage = nil
    }

    func syncNow() {
        guard let engine else {
            if isEnabled { startEngine(thenSync: true) }
            return
        }
        isWorking = true
        Task {
            await engine.syncNow()
            isWorking = false
        }
    }

    // MARK: - Engine

    private func startEngine(thenSync: Bool) {
        let engine = CloudSyncEngine(
            store: store,
            containerIdentifier: Self.containerIdentifier,
            zoneName: zoneName,
            onApplied: { [weak self] _ in
                Task { @MainActor in self?.appliedGeneration += 1 }
            },
            onStatus: { [weak self] status in
                Task { @MainActor in self?.update(status) }
            })
        self.engine = engine
        isWorking = true
        Task {
            await engine.start()
            if thenSync { await engine.syncNow() }
            isWorking = false
        }
    }

    private func update(_ status: CloudSyncEngine.Status) {
        if let last = status.lastSyncedAt { lastSyncedAt = last }
        errorMessage = status.lastError
    }
}

import CloudKit
import Foundation
import os

/// Keeps this device's ledger and iCloud in step (docs/sync.md), on top of
/// `CKSyncEngine`, which schedules the work, listens for pushes, batches,
/// retries and remembers where it got to.
///
/// Infrastructure, like `PlaidSyncEngine`: it talks to CloudKit and to
/// storage through `SyncStoreProtocol`, and nothing else calls into it but
/// `CloudSyncCoordinator`. Rows reach it through the outbox the database
/// triggers fill, so use cases know nothing about sync.
///
/// Each Plaid environment syncs into its own zone, so a mock or sandbox run
/// never mixes demo rows into the real ledger.
actor CloudSyncEngine: CKSyncEngineDelegate {

    struct Status: Equatable, Sendable {
        var lastSyncedAt: Date?
        var lastError: String?
        /// A record came from a newer Cedar; updating this device resumes it.
        var needsNewerApp = false
        /// Signed out of iCloud (or iCloud Drive off) on this device.
        var accountUnavailable = false
    }

    private static let stateKey = "engine"
    private static let log = Logger(subsystem: "com.oceanchen.Cedar", category: "CloudSync")

    private let store: SyncStoreProtocol
    private let container: CKContainer
    private let zoneID: CKRecordZone.ID
    private let onApplied: @Sendable (SyncApplyOutcome) -> Void
    private let onStatus: @Sendable (Status) -> Void

    private var engine: CKSyncEngine?
    private var status = Status()
    private var drainPending = false

    init(
        store: SyncStoreProtocol,
        containerIdentifier: String,
        zoneName: String,
        onApplied: @escaping @Sendable (SyncApplyOutcome) -> Void,
        onStatus: @escaping @Sendable (Status) -> Void
    ) {
        self.store = store
        self.container = CKContainer(identifier: containerIdentifier)
        self.zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        self.onApplied = onApplied
        self.onStatus = onStatus
    }

    // MARK: - Control

    /// Starts syncing. Safe to call again; a running engine is kept.
    func start() async {
        guard engine == nil else { return }

        if let accountStatus = try? await container.accountStatus(), accountStatus != .available {
            status.accountUnavailable = true
            status.lastError = "iCloud isn't available on this device. Sign in to iCloud in System Settings."
            onStatus(status)
            return
        }
        status.accountUnavailable = false

        let saved = (try? store.loadState(key: Self.stateKey))
            .flatMap { $0 }
            .flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
        let configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: saved,
            delegate: self)
        let engine = CKSyncEngine(configuration)
        self.engine = engine
        if saved == nil {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        }

        store.observeOutbox { [weak self] in
            Task { await self?.scheduleDrain() }
        }
        drainOutbox()
    }

    func stop() async {
        await engine?.cancelOperations()
        engine = nil
    }

    /// Fetches what changed in iCloud, then sends what changed here.
    func syncNow() async {
        guard let engine else { return }
        drainOutbox()
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            status.lastSyncedAt = Date()
            status.lastError = nil
        } catch {
            status.lastError = Self.describe(error)
        }
        onStatus(status)
    }

    // MARK: - Outbox → engine

    /// Coalesces bursts of commits (a Plaid sync writes hundreds of rows)
    /// into one hand-over to the engine.
    private func scheduleDrain() async {
        guard !drainPending else { return }
        drainPending = true
        try? await Task.sleep(for: .seconds(1))
        drainPending = false
        drainOutbox()
    }

    /// Tells the engine about every row changed here. Entries stay in the
    /// outbox until iCloud confirms them, so this is safe to repeat: the
    /// engine keeps one pending change per record.
    private func drainOutbox() {
        guard let engine, let entries = try? store.outboxEntries(), !entries.isEmpty else { return }
        let changes: [CKSyncEngine.PendingRecordZoneChange] = entries.map { entry in
            let id = CKRecord.ID(recordName: entry.recordName, zoneID: zoneID)
            let exists = (try? store.record(named: entry.recordName)) != nil
            return exists ? .saveRecord(id) : .deleteRecord(id)
        }
        engine.state.add(pendingRecordZoneChanges: changes)
    }

    // MARK: - CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            if let data = try? JSONEncoder().encode(update.stateSerialization) {
                try? store.saveState(data, key: Self.stateKey)
            }

        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                status.accountUnavailable = false
                status.lastError = nil
            case .signOut, .switchAccounts:
                // The ledger stays as it is on this device. Signing back in
                // to the same account picks up where it left off.
                status.accountUnavailable = true
                status.lastError = "Signed out of iCloud. This device's ledger is no longer syncing."
            @unknown default:
                break
            }
            onStatus(status)

        case .fetchedDatabaseChanges(let changes):
            if changes.deletions.contains(where: { $0.zoneID == zoneID }) {
                status.lastError = "Cedar's iCloud data was deleted. Turn sync off and on to upload this device's ledger again."
                onStatus(status)
            }

        case .fetchedRecordZoneChanges(let changes):
            let records = changes.modifications.compactMap { CloudRecordMapper.syncRecord(from: $0.record) }
            let deletions = changes.deletions.map(\.recordID.recordName)
            apply(records, deletions: deletions)

        case .sentRecordZoneChanges(let sent):
            handleSent(sent, syncEngine: syncEngine)

        case .didFetchChanges, .didSendChanges:
            status.lastSyncedAt = Date()
            if !status.accountUnavailable && !status.needsNewerApp { status.lastError = nil }
            onStatus(status)

        case .sentDatabaseChanges(let sent):
            if let failure = sent.failedZoneSaves.first {
                status.lastError = Self.describe(failure.error)
                onStatus(status)
            }

        case .willFetchChanges, .willFetchRecordZoneChanges,
             .didFetchRecordZoneChanges, .willSendChanges:
            break

        @unknown default:
            break
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !pending.isEmpty else { return nil }
        // Read the rows up front: the batch builder's closure can't share
        // mutable state.
        var ready: [CKRecord.ID: CKRecord] = [:]
        var vanished: [CKRecord.ID] = []
        for change in pending {
            guard case .saveRecord(let recordID) = change else { continue }
            if let record = try? store.record(named: recordID.recordName),
               let ckRecord = try? CloudRecordMapper.ckRecord(from: record, zoneID: zoneID) {
                ready[recordID] = ckRecord
            } else {
                vanished.append(recordID)
            }
        }
        // Deleted here since it was queued: send a deletion instead.
        if !vanished.isEmpty {
            syncEngine.state.remove(pendingRecordZoneChanges: vanished.map { .saveRecord($0) })
            syncEngine.state.add(pendingRecordZoneChanges: vanished.map { .deleteRecord($0) })
        }
        let records = ready
        let sendable = pending.filter {
            if case .saveRecord(let id) = $0 { return records[id] != nil }
            return true
        }
        let batch = await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: sendable) { records[$0] }
        return batch
    }

    // MARK: - Applying and confirming

    private func apply(_ records: [SyncRecord], deletions: [String]) {
        guard !records.isEmpty || !deletions.isEmpty else { return }
        do {
            let outcome = try store.apply(records, deletions: deletions)
            if outcome.needsNewerApp && !status.needsNewerApp {
                status.needsNewerApp = true
                status.lastError = "Another device runs a newer Cedar. Update Cedar on this device to keep syncing."
                onStatus(status)
            }
            if outcome.changedAnything { onApplied(outcome) }
        } catch {
            Self.log.error("apply failed: \(error.localizedDescription, privacy: .public)")
            status.lastError = Self.describe(error)
            onStatus(status)
        }
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, syncEngine: CKSyncEngine) {
        for saved in sent.savedRecords {
            try? store.markSent(
                recordName: saved.recordID.recordName,
                systemFields: CloudRecordMapper.archive(saved),
                modifiedAt: CloudRecordMapper.modifiedAt(of: saved))
        }
        for deleted in sent.deletedRecordIDs {
            try? store.markDeleted(recordName: deleted.recordName)
        }

        var retry: [CKSyncEngine.PendingRecordZoneChange] = []
        for failure in sent.failedRecordSaves {
            let recordID = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                // Changed on another device too. Last writer wins: applying the
                // server's version keeps ours if ours is newer, and then ours
                // goes again, carrying the server's change tag.
                guard let server = failure.error.serverRecord,
                      let incoming = CloudRecordMapper.syncRecord(from: server),
                      let outcome = try? store.apply([incoming], deletions: [])
                else {
                    retry.append(.saveRecord(recordID))
                    continue
                }
                if outcome.keptLocal > 0 {
                    retry.append(.saveRecord(recordID))
                } else if outcome.changedAnything {
                    onApplied(outcome)
                }
            case .zoneNotFound:
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                retry.append(.saveRecord(recordID))
            case .unknownItem:
                // Our change tag points at a record iCloud no longer has.
                try? store.forgetSystemFields(recordName: recordID.recordName)
                retry.append(.saveRecord(recordID))
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
                 .notAuthenticated, .operationCancelled, .requestRateLimited:
                // CKSyncEngine retries these itself.
                break
            default:
                Self.log.error("save failed: \(failure.error.localizedDescription, privacy: .public)")
                status.lastError = Self.describe(failure.error)
                onStatus(status)
            }
        }
        if !retry.isEmpty {
            syncEngine.state.add(pendingRecordZoneChanges: retry)
        }
    }

    private static func describe(_ error: Error) -> String {
        log.error("sync error: \(String(describing: error), privacy: .public)")
        if let ckError = error as? CKError {
            switch ckError.code {
            case .quotaExceeded: return "Your iCloud storage is full."
            case .notAuthenticated: return "Sign in to iCloud to sync."
            case .networkFailure, .networkUnavailable: return "No connection to iCloud right now."
            case .partialFailure:
                // The batch's own error says only "failed"; the first item's
                // error says why.
                if let first = ckError.partialErrorsByItemID?.values.first {
                    return describe(first)
                }
            default: break
            }
            return "\(ckError.localizedDescription) (CloudKit error \(ckError.code.rawValue))"
        }
        let nsError = error as NSError
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            return "\(nsError.localizedDescription): \(describe(underlying))"
        }
        return "\(nsError.localizedDescription) (\(nsError.domain) \(nsError.code))"
    }
}

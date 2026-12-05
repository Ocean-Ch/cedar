import Foundation
import os

/// Keeps this device's ledger and the sync server in step (docs/sync.md).
///
/// A sync is a push then a pull. The push sends every row in the outbox the
/// database triggers fill, encrypted; the server keeps the newest version of
/// each. The pull reads the server's change feed from where this device last
/// stopped and applies what other devices wrote, last writer winning.
///
/// Infrastructure, like `PlaidSyncEngine`: it talks to the server through
/// `SyncTransport` and to storage through `SyncStoreProtocol`, and only
/// `CloudSyncCoordinator` calls into it. Use cases know nothing about sync.
actor LedgerSyncEngine {

    struct Status: Equatable, Sendable {
        var lastSyncedAt: Date?
        var lastError: String?
        /// A record came from a newer Cedar; updating this device resumes it.
        var needsNewerApp = false
        /// Another device replaced the synced ledger since this one joined.
        var replacedElsewhere = false
    }

    static let epochKey = "epoch"
    static let cursorKey = "cursor"
    private static let pushBatch = 200
    private static let pullPage = 500
    private static let log = Logger(subsystem: "com.oceanchen.Cedar", category: "LedgerSync")

    private let store: SyncStoreProtocol
    private let transport: SyncTransport
    private let keys: SyncKeys
    private let ledger: String
    private let interval: Duration
    private let onApplied: @Sendable (SyncApplyOutcome) -> Void
    private let onStatus: @Sendable (Status) -> Void

    private var status = Status()
    private var started = false
    private var running = false
    private var runAgain = false
    private var pushScheduled = false
    private var timer: Task<Void, Never>?

    init(
        store: SyncStoreProtocol,
        transport: SyncTransport,
        keys: SyncKeys,
        ledger: String,
        interval: Duration = .seconds(300),
        onApplied: @escaping @Sendable (SyncApplyOutcome) -> Void,
        onStatus: @escaping @Sendable (Status) -> Void
    ) {
        self.store = store
        self.transport = transport
        self.keys = keys
        self.ledger = ledger
        self.interval = interval
        self.onApplied = onApplied
        self.onStatus = onStatus
    }

    // MARK: - Control

    /// Starts reacting to local changes and checking the server periodically.
    func start() {
        guard !started else { return }
        started = true
        store.observeOutbox { [weak self] in
            Task { await self?.scheduleSync() }
        }
        let interval = self.interval
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                await self?.syncNow()
            }
        }
    }

    func stop() {
        started = false
        timer?.cancel()
        timer = nil
    }

    /// Pushes local changes, then pulls everyone else's. A call made while a
    /// sync runs makes that sync go round once more instead of overlapping.
    func syncNow() async {
        guard started else { return }
        if running {
            runAgain = true
            return
        }
        running = true
        repeat {
            runAgain = false
            await runOnce()
        } while runAgain && started
        running = false
    }

    /// Coalesces bursts of commits (a Plaid sync writes hundreds of rows)
    /// into one sync. Commits that leave nothing to send (the sync's own
    /// bookkeeping) don't start one.
    private func scheduleSync() async {
        guard started, !pushScheduled else { return }
        pushScheduled = true
        try? await Task.sleep(for: .seconds(2))
        pushScheduled = false
        guard let pending = try? store.outboxEntries(), !pending.isEmpty else { return }
        await syncNow()
    }

    // MARK: - One sync

    private func runOnce() async {
        do {
            guard let epochData = try store.loadState(key: Self.epochKey),
                  let epoch = String(data: epochData, encoding: .utf8)
            else { return }
            try await push(epoch: epoch)
            try await pull(epoch: epoch)
            status.lastSyncedAt = Date()
            status.replacedElsewhere = false
            status.lastError = status.needsNewerApp ? Self.newerAppMessage : nil
        } catch SyncTransportError.epochChanged {
            status.replacedElsewhere = true
            status.lastError = "Another device replaced the synced ledger. Use the synced ledger to follow it, or start with this device to replace it again."
        } catch {
            Self.log.error("sync failed: \(String(describing: error), privacy: .public)")
            status.lastError = Self.describe(error)
        }
        onStatus(status)
    }

    private func push(epoch: String) async throws {
        let entries = try store.outboxEntries()
        for start in stride(from: 0, to: entries.count, by: Self.pushBatch) {
            let chunk = entries[start..<min(start + Self.pushBatch, entries.count)]
            var wire: [SyncWireRecord] = []
            var sent: [String: (recordName: String, modifiedAt: Date)] = [:]
            for entry in chunk {
                let record = try store.record(named: entry.recordName)
                let modifiedAt = record?.modifiedAt ?? entry.changedAt
                let id = keys.recordID(entry.recordName)
                let blob = try keys.seal(SyncEnvelope(recordName: entry.recordName, record: record), id: id)
                wire.append(SyncWireRecord(
                    id: id, modifiedAt: Self.milliseconds(modifiedAt), deleted: record == nil, blob: blob))
                sent[id] = (entry.recordName, modifiedAt)
            }
            // The server refuses a record it has a newer version of; the
            // entry stays queued and the pull brings that version, which
            // then replaces ours here.
            let accepted = try await transport.push(ledger: ledger, epoch: epoch, records: wire)
            for id in accepted {
                guard let row = sent[id] else { continue }
                try store.markSent(recordName: row.recordName, modifiedAt: row.modifiedAt)
            }
        }
    }

    private func pull(epoch: String) async throws {
        // Records held for a newer app or a missing parent get another try.
        record(try store.retryDeferred())

        var cursor = try store.loadState(key: Self.cursorKey)
            .flatMap { String(data: $0, encoding: .utf8) }
            .flatMap { Int64($0) } ?? 0
        while true {
            let page = try await transport.pull(ledger: ledger, epoch: epoch, since: cursor, limit: Self.pullPage)
            var records: [SyncRecord] = []
            var deletions: [SyncDeletion] = []
            for entry in page.records {
                guard let envelope = try? keys.open(entry.blob, id: entry.id) else {
                    // Not ours to read (a different secret wrote it); skip it
                    // rather than stall the feed.
                    Self.log.error("unreadable record \(entry.id, privacy: .public)")
                    continue
                }
                if entry.deleted {
                    deletions.append(SyncDeletion(
                        recordName: envelope.recordName, modifiedAt: Self.date(entry.modifiedAt)))
                } else if let record = envelope.record {
                    records.append(record)
                }
            }
            record(try store.apply(records, deletions: deletions))
            cursor = page.cursor
            try store.saveState(Data(String(cursor).utf8), key: Self.cursorKey)
            if !page.more { break }
        }
    }

    private func record(_ outcome: SyncApplyOutcome) {
        if outcome.needsNewerApp { status.needsNewerApp = true }
        if outcome.changedAnything { onApplied(outcome) }
    }

    // MARK: - Helpers

    private static let newerAppMessage =
        "Another device runs a newer Cedar. Update Cedar on this device to get all of its changes."

    static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    static func date(_ milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case SyncTransportError.unauthorized:
            return "The sync server didn't accept this device's sync key."
        case SyncTransportError.noLedger:
            return "There's no synced ledger on the server yet. Start with this device on the device whose ledger you want to keep."
        case SyncTransportError.epochChanged:
            return "Another device replaced the synced ledger."
        case SyncTransportError.server(413, _):
            return "Your synced ledger has reached the sync server's size limit. Changes stay on this device."
        case SyncTransportError.server(429, _):
            return "The sync server is busy. Cedar will try again in a few minutes."
        case SyncTransportError.server(507, _):
            return "The sync server is full right now. Changes stay on this device."
        case SyncTransportError.server(let status, let message):
            return "The sync server failed (\(status)): \(message)"
        case let urlError as URLError:
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut:
                return "No connection to the sync server right now."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "Can't reach the sync server. Check its address."
            default:
                return "Can't reach the sync server: \(urlError.localizedDescription)"
            }
        case let appError as AppError:
            return appError.localizedDescription
        default:
            return error.localizedDescription
        }
    }
}

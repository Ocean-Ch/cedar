import Foundation

/// What ledger sync needs from storage: the rows changed locally, a way to
/// apply rows that changed elsewhere, and somewhere to keep its own state.
/// Storage-neutral on purpose: `Cedar/Sync/` speaks HTTP and crypto, this
/// protocol speaks `SyncRecord`, and only the GRDB implementation knows SQL.
///
/// Thread-safe: the sync engine calls it from its own actor.
protocol SyncStoreProtocol: AnyObject, Sendable {
    /// This app's newest migration id, stamped on every record it writes.
    func schemaVersion() throws -> String

    /// Rows changed on this device and not yet confirmed by the server.
    func outboxEntries() throws -> [SyncOutboxEntry]

    /// The row behind a record, ready to send; `nil` when the row is gone,
    /// which means the record should be deleted.
    func record(named recordName: String) throws -> SyncRecord?

    /// The server has the row (or its deletion) as of `modifiedAt`: drop the
    /// outbox entry unless the row changed again since, and remember the
    /// version so the server's echo of it isn't applied again.
    func markSent(recordName: String, modifiedAt: Date) throws

    /// Applies records and deletions received from the server. Last writer
    /// wins: a row changed here after the incoming version is kept and sent
    /// instead.
    func apply(_ records: [SyncRecord], deletions: [SyncDeletion]) throws -> SyncApplyOutcome

    /// Retries records held back earlier (see `SyncApplyOutcome.deferred`).
    func retryDeferred() throws -> SyncApplyOutcome

    /// Queues every synced row, for the device whose ledger starts the sync.
    func enqueueAll() throws

    /// Empties every synced table and all sync bookkeeping, so this device
    /// can take the synced ledger instead of its own.
    func resetForAdoption() throws

    /// Whether this device has a ledger of its own: any account or
    /// transaction. Seeded categories don't count.
    func hasLedgerData() throws -> Bool

    /// Removes sync bookkeeping (cursor, epoch, record versions, held-back
    /// records) but keeps the ledger. Used when sync is turned off.
    func forgetSyncState() throws

    func loadState(key: String) throws -> Data?
    func saveState(_ data: Data?, key: String) throws

    /// Calls `onChange` after any commit that touches the outbox.
    func observeOutbox(_ onChange: @escaping @Sendable () -> Void)
}

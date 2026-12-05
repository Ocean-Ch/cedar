import Foundation

/// What iCloud sync needs from storage: the rows changed locally, a way to
/// apply rows that changed elsewhere, and somewhere to keep its own state.
/// Storage-neutral on purpose: `Cedar/Sync/` speaks CloudKit, this protocol
/// speaks `SyncRecord`, and only the GRDB implementation knows SQL.
///
/// Thread-safe: the CloudKit engine calls it from its own actor.
protocol SyncStoreProtocol: AnyObject, Sendable {
    /// This app's newest migration id, stamped on every record it writes.
    func schemaVersion() throws -> String

    /// Rows changed on this device and not yet confirmed in iCloud.
    func outboxEntries() throws -> [SyncOutboxEntry]

    /// The row behind a record, ready to send; `nil` when the row is gone,
    /// which means the record should be deleted.
    func record(named recordName: String) throws -> SyncRecord?

    /// iCloud has the row as of `modifiedAt`: keep its system fields and drop
    /// the outbox entry unless the row changed again since.
    func markSent(recordName: String, systemFields: Data?, modifiedAt: Date) throws

    /// iCloud deleted the record: drop the outbox entry and its metadata.
    func markDeleted(recordName: String) throws

    /// CloudKit's system fields for a record, if it has been sent or received.
    func systemFields(recordName: String) throws -> Data?

    /// Drops stale system fields — iCloud no longer has the record — so the
    /// next send creates it afresh.
    func forgetSystemFields(recordName: String) throws

    /// Applies records and deletions received from iCloud. Last writer wins:
    /// a row changed here after the incoming version is kept and sent instead.
    func apply(_ records: [SyncRecord], deletions: [String]) throws -> SyncApplyOutcome

    /// Retries records held back earlier (see `SyncApplyOutcome.deferred`).
    func retryDeferred() throws -> SyncApplyOutcome

    /// Queues every synced row, for the first device to turn sync on.
    func enqueueAll() throws

    /// Empties every synced table and all sync bookkeeping, so this device
    /// can take the ledger from iCloud instead of its own.
    func resetForAdoption() throws

    /// Removes sync bookkeeping (engine state, record metadata, held-back
    /// records) but keeps the ledger. Used when sync is turned off.
    func forgetSyncState() throws

    func loadState(key: String) throws -> Data?
    func saveState(_ data: Data?, key: String) throws

    /// Calls `onChange` after any commit that touches the outbox.
    func observeOutbox(_ onChange: @escaping @Sendable () -> Void)
}

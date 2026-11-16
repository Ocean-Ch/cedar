import Foundation

/// Data access contract for per-day account market values. No business
/// logic — persistence only.
protocol AccountValueSnapshotRepositoryProtocol {
    /// Every snapshot, oldest first.
    func fetchAll() throws -> [AccountValueSnapshot]
    /// Inserts the snapshot, or replaces the one already stored for the same
    /// account and day.
    func save(_ snapshot: AccountValueSnapshot) throws
}

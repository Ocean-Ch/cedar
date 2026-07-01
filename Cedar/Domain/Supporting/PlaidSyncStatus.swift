import Foundation

/// Lifecycle of a `PlaidConnection`'s sync. Surfaced in the Settings Bank
/// Sync UI: idle = green dot, syncing = spinner, error = warning with the
/// stored `lastErrorMessage`.
enum PlaidSyncStatus: String, Codable, CaseIterable {
    case idle
    case syncing
    case error
}

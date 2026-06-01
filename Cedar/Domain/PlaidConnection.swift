import Foundation

/// One connected institution via Plaid Link. Owns the cursor used by
/// `/transactions/sync` and the keychain tag that locates the institution's
/// access token. The token itself never lives on this struct.
struct PlaidConnection: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var institutionId: String
    var institutionName: String
    var keychainTag: String
    var cursor: String?
    var lastSyncedAt: Date?
    var syncStatus: PlaidSyncStatus
    var lastErrorMessage: String?
}

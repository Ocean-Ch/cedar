import Foundation

/// A row deleted on another device: which one, and when. Like any other
/// change it loses to a newer edit made here.
struct SyncDeletion: Equatable, Sendable {
    var recordName: String
    var modifiedAt: Date
}

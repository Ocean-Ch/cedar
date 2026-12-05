import Foundation

/// A row changed on this device and not yet confirmed in iCloud.
struct SyncOutboxEntry: Equatable, Sendable {
    var recordName: String
    var changedAt: Date
}

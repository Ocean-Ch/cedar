import Foundation

/// What applying a batch of changes from other devices did.
struct SyncApplyOutcome: Equatable, Sendable {
    var applied = 0
    var deleted = 0
    /// Held back: written by a newer Cedar, or waiting for a row it refers to.
    var deferred = 0
    /// Kept the local version because it changed after the incoming one.
    var keptLocal = 0
    /// At least one record came from a newer schema than this app knows.
    var needsNewerApp = false

    var changedAnything: Bool { applied > 0 || deleted > 0 }

    mutating func add(_ other: SyncApplyOutcome) {
        applied += other.applied
        deleted += other.deleted
        deferred += other.deferred
        keptLocal += other.keptLocal
        needsNewerApp = needsNewerApp || other.needsNewerApp
    }
}

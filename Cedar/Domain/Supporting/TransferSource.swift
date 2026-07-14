import Foundation

/// Who paired a transaction into a transfer. `nil` alongside a nil
/// `transferPairId` means the row is not a transfer; a paired row always
/// carries a source (migration 008 backfills pre-provenance pairs).
///
/// `auto` pairs are re-derivable: the sync's reconcile pass may unlink them
/// when its matching rules tighten. `manual` is direct user intent — created
/// via `MarkTransferUseCase` / `CreateTransferUseCase` — and is only ever
/// undone by an explicit unmark, never by an automatic pass.
enum TransferSource: String, Codable, Equatable {
    /// Paired by the user (or an agent acting on the user's confirmation).
    case manual
    /// Paired by `PlaidSyncEngine.pairTransfers()`'s matcher.
    case auto
}

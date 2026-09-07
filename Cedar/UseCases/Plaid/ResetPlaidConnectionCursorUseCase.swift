import Foundation

/// Clears a connection's `/transactions/sync` cursor so the next sync replays
/// the institution's full history instead of only what changed since the last
/// pass.
///
/// The cursor is Plaid's "you have seen everything up to here" marker, and the
/// sync engine advances it per page. That is normally what you want, but it
/// makes one failure permanent: a transaction skipped at import — most often
/// because its Plaid account had no `plaid_account_link` yet — is already past
/// the cursor, so no later sync will offer it again. Clearing the cursor is the
/// only way back to it.
///
/// Re-importing does not duplicate or overwrite anything. A replayed page
/// arrives as `added`, and that path skips any transaction whose
/// `plaidTransactionId` is already on a Plaid-sourced row, so existing rows
/// keep their categories, tags, notes, and transfer pairing. Only genuinely
/// missing transactions are inserted.
struct ResetPlaidConnectionCursorUseCase {

    struct Input {
        var id: UUID
    }

    private let connections: PlaidConnectionRepositoryProtocol

    init(connections: PlaidConnectionRepositoryProtocol) {
        self.connections = connections
    }

    /// Returns the connection with its cursor cleared, ready to sync.
    @discardableResult
    func execute(_ input: Input) throws -> PlaidConnection {
        guard var connection = try connections.fetch(id: input.id) else {
            throw AppError.notFound
        }
        connection.cursor = nil
        try connections.save(connection)
        return connection
    }
}

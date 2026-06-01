import Foundation

/// Reads every Plaid connection the user has set up. Settings → Bank Sync
/// renders one row per result and the sync engine drives loops off this
/// list at app launch.
struct GetPlaidConnectionsUseCase {

    private let connections: PlaidConnectionRepositoryProtocol

    init(connections: PlaidConnectionRepositoryProtocol) {
        self.connections = connections
    }

    func execute() throws -> [PlaidConnection] {
        try connections.fetchAll()
    }
}

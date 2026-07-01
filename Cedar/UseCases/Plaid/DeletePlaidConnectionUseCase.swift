import Foundation

/// Disconnects a Plaid institution. Per spec, `transaction` rows are
/// preserved (importSource = "plaid" stays as historical record); only the
/// connection, its account mappings, and its access token are removed.
struct DeletePlaidConnectionUseCase {

    struct Input {
        var id: UUID
    }

    private let connections: PlaidConnectionRepositoryProtocol
    private let links: PlaidAccountLinkRepositoryProtocol
    private let keychain: PlaidKeychainService

    init(
        connections: PlaidConnectionRepositoryProtocol,
        links: PlaidAccountLinkRepositoryProtocol,
        keychain: PlaidKeychainService
    ) {
        self.connections = connections
        self.links = links
        self.keychain = keychain
    }

    func execute(_ input: Input) throws {
        guard let connection = try connections.fetch(id: input.id) else {
            throw AppError.notFound
        }
        try links.deleteAll(connectionId: input.id)
        try connections.delete(id: input.id)
        keychain.deleteAccessToken(keychainTag: connection.keychainTag)
    }
}

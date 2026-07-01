import Foundation

/// Persists a freshly-completed Plaid Link session as a `plaid_connection`
/// row. Caller is responsible for already having written the access token
/// to Keychain at `keychainTag`.
struct CreatePlaidConnectionUseCase {

    struct Input {
        var id: UUID
        var institutionId: String
        var institutionName: String
        var keychainTag: String
    }

    private let connections: PlaidConnectionRepositoryProtocol

    init(connections: PlaidConnectionRepositoryProtocol) {
        self.connections = connections
    }

    func execute(_ input: Input) throws -> PlaidConnection {
        guard !input.institutionId.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Institution ID cannot be empty")
        }
        guard !input.institutionName.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Institution name cannot be empty")
        }
        guard !input.keychainTag.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Keychain tag cannot be empty")
        }

        let connection = PlaidConnection(
            id: input.id,
            createdAt: Date(),
            institutionId: input.institutionId,
            institutionName: input.institutionName,
            keychainTag: input.keychainTag,
            cursor: nil,
            lastSyncedAt: nil,
            syncStatus: .idle,
            lastErrorMessage: nil
        )
        try connections.save(connection)
        return connection
    }
}

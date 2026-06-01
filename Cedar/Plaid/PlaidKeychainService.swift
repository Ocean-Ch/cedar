import Foundation
import Security

/// Stores Plaid BYOK secrets (client_id, secret, per-connection access tokens) in
/// the user's iCloud Keychain. Each item is `kSecClassGenericPassword` with
/// `kSecAttrSynchronizable = true` so credentials follow the user between
/// devices.
///
/// Access tokens are scoped per `plaid_connection.id` using the keychainTag
/// stored alongside the row, so disconnecting one institution removes only
/// that institution's token.
struct PlaidKeychainService {

    // MARK: - Account key scheme

    /// Account key for the shared Plaid `client_id`.
    static let clientIDAccount = "cedar.plaid.client_id"
    /// Account key for the shared Plaid `secret`.
    static let secretAccount = "cedar.plaid.secret"
    /// Account key prefix for per-institution access tokens. The full account
    /// key is `cedar.plaid.token.<plaid_connection.id>`.
    static let accessTokenAccountPrefix = "cedar.plaid.token."

    private static let service = "com.oceanchen.Cedar.Plaid"

    /// Builds the keychainTag column value persisted on `plaid_connection`.
    /// The tag IS the account key — keeping them identical means a future
    /// migration of the storage scheme only needs to touch one place.
    static func keychainTag(forConnectionID id: UUID) -> String {
        accessTokenAccountPrefix + id.uuidString
    }

    // MARK: - Public API

    func saveClientID(_ value: String) throws {
        try set(value, account: Self.clientIDAccount)
    }

    func getClientID() -> String? {
        get(account: Self.clientIDAccount)
    }

    func saveSecret(_ value: String) throws {
        try set(value, account: Self.secretAccount)
    }

    func getSecret() -> String? {
        get(account: Self.secretAccount)
    }

    func saveAccessToken(_ value: String, keychainTag: String) throws {
        try set(value, account: keychainTag)
    }

    func getAccessToken(keychainTag: String) -> String? {
        get(account: keychainTag)
    }

    func deleteAccessToken(keychainTag: String) {
        delete(account: keychainTag)
    }

    /// Removes the shared client_id and secret. Per-connection access tokens
    /// must be cleared separately via `deleteAccessToken`.
    func deleteCredentials() {
        delete(account: Self.clientIDAccount)
        delete(account: Self.secretAccount)
    }

    /// Convenience used by Flow A's credential sheet to check whether the
    /// user has previously saved Plaid keys without exposing the values.
    var hasCredentials: Bool {
        getClientID()?.isEmpty == false && getSecret()?.isEmpty == false
    }

    // MARK: - Keychain primitives

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
        ]
    }

    private func set(_ value: String, account: String) throws {
        guard let data = value.data(using: .utf8) else {
            throw AppError.validationFailed("Could not encode keychain value")
        }
        let query = baseQuery(account: account)
        let attributes: [String: Any] = [kSecValueData as String: data]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            let addStatus = SecItemAdd(insert as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw AppError.databaseError(Self.keychainError(addStatus))
            }
            return
        }
        guard status == errSecSuccess else {
            throw AppError.databaseError(Self.keychainError(status))
        }
    }

    private func get(account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private func delete(account: String) {
        let query = baseQuery(account: account)
        SecItemDelete(query as CFDictionary)
    }

    private static func keychainError(_ status: OSStatus) -> NSError {
        let message = (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error"
        return NSError(
            domain: "com.oceanchen.Cedar.PlaidKeychain",
            code: Int(status),
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

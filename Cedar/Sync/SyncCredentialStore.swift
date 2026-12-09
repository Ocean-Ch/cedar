import Foundation
import Security

/// Where the sync server is and the secret that unlocks it, kept in the
/// iCloud Keychain so every device signed in to the same Apple ID has them.
/// The first device to turn sync on creates them; the others find them here.
/// The iCloud Keychain doesn't count against iCloud storage.
struct SyncCredentials: Codable, Equatable, Sendable {
    var serverURL: URL
    var secret: Data
}

struct SyncCredentialStore: Sendable {
    private static let service = "com.oceanchen.Cedar.Sync"

    /// DEBUG runs pointed at a local server keep their own credentials, so a
    /// test run never replaces the real ones.
    private let account: String

    init(account: String = "ledger") {
        self.account = account
    }

    func load() throws -> SyncCredentials? {
        var query = baseQuery
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { return nil }
            return try JSONDecoder().decode(SyncCredentials.self, from: data)
        case errSecItemNotFound:
            return nil
        default:
            throw Self.error(status)
        }
    }

    /// Whether this build can use the iCloud Keychain at all. An unsigned
    /// (ad-hoc) build has no keychain access group, and the data protection
    /// keychain refuses it every read with `errSecMissingEntitlement`. Then
    /// the key can never arrive here, however long you wait. Asks for
    /// attributes only, so it reads no secret and never prompts.
    var isReachable: Bool {
        var query = baseQuery
        query[kSecReturnAttributes as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        return SecItemCopyMatching(query as CFDictionary, &result) != errSecMissingEntitlement
    }

    func save(_ credentials: SyncCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        // Readable while the screen is locked (after the first unlock since
        // boot), so a sync that runs on a timer or in the background works.
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let insert = baseQuery.merging(attributes) { _, new in new }
            status = SecItemAdd(insert as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Self.error(status) }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: kCFBooleanTrue as Any,
            kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
        ]
    }

    private static func error(_ status: OSStatus) -> AppError {
        let reason = (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error"
        return AppError.validationFailed("Couldn't use the sync key in your Keychain: \(reason) (OSStatus \(status)).")
    }
}

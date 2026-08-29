import Foundation
import Security

/// The client_id / secret pair the user pastes from their Plaid dashboard.
/// Persisted as a JSON blob under a single Keychain account key — see
/// `PlaidKeychainService.saveCredentials`.
struct PlaidCredentials: Codable, Equatable {
    var clientID: String
    var secret: String
}

/// Outcome of a Keychain read. Exists so callers can tell "this item was never
/// stored" apart from "the Keychain wouldn't give it to us" — the first means
/// the connection must be re-linked, the second usually means the Keychain is
/// locked or an access prompt was dismissed, and the token is still there.
enum KeychainLookup {
    case found(String)
    /// `errSecItemNotFound` — genuinely absent.
    case absent
    /// Any other `OSStatus`: locked keychain (-25308), dismissed prompt (-128),
    /// auth failure (-25293), missing entitlement (-34018), and friends.
    case failed(OSStatus)

    /// User-facing explanation for the non-`found` cases, with the raw
    /// OSStatus kept in the message so a failure can be looked up without a
    /// rebuild. Nil when the lookup succeeded.
    var failureMessage: String? {
        switch self {
        case .found:
            return nil
        case .absent:
            return "No access token stored for this connection — reconnect the bank to restore it."
        case .failed(let status):
            let reason = (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error"
            return "Keychain refused the access token: \(reason) (OSStatus \(status)). The token is likely intact — unlock your Keychain or allow access, then sync again."
        }
    }
}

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

    /// Combined client_id + secret blob. Stored as a single Keychain item
    /// (JSON-encoded `PlaidCredentials`) so opening the credentials sheet
    /// reads ONE item, not two. On macOS Debug builds (ad-hoc signed) every
    /// Keychain read can trigger an ACL prompt; halving the read count
    /// halves the prompt count.
    ///
    /// Suffixed by `PlaidEnvironment` so sandbox credentials live under a
    /// distinct account and never overwrite the production pair (production
    /// suffix is empty, preserving the original key).
    static var credentialsAccount: String {
        "cedar.plaid.credentials" + PlaidEnvironment.current.keychainSuffix
    }
    /// Account key prefix for per-institution access tokens. The full account
    /// key is `cedar.plaid.token.<plaid_connection.id>`.
    static let accessTokenAccountPrefix = "cedar.plaid.token."

    /// UserDefaults-backed flag mirroring "credentials exist in Keychain".
    /// Lets `hasCredentials` answer without touching the Keychain — no ACL
    /// prompt for the existence check. Kept in sync by `saveCredentials`
    /// / `deleteCredentials` only. Env-suffixed to match `credentialsAccount`
    /// so the "saved" hint reflects the current environment's credentials.
    private static var credentialsExistFlag: String {
        "cedar.plaid.credentialsExist" + PlaidEnvironment.current.keychainSuffix
    }

    private static let service = "com.oceanchen.Cedar.Plaid"

    /// Builds the keychainTag column value persisted on `plaid_connection`.
    /// The tag IS the account key — keeping them identical means a future
    /// migration of the storage scheme only needs to touch one place.
    ///
    /// Suffixed by `PlaidEnvironment` (empty for production, ".sandbox" for
    /// sandbox) so a sandbox token and a production token are distinct
    /// Keychain items even though connection UUIDs are unique. Without this,
    /// orphaned-token detection can't tell which environment a leftover token
    /// belongs to (the token value itself is env-stamped, but reading it costs
    /// an ACL prompt). Existing un-suffixed tokens keep working because the tag
    /// is read back from the `plaid_connection` row verbatim.
    static func keychainTag(forConnectionID id: UUID) -> String {
        accessTokenAccountPrefix + id.uuidString + PlaidEnvironment.current.keychainSuffix
    }

    /// All access-token account keys for the CURRENT environment (attributes
    /// only — no `kSecValueData`, so no ACL prompt). Used to detect tokens
    /// whose `plaid_connection` row was lost but whose Plaid Item (slot)
    /// survives, so the connection can be rebuilt without a new Link.
    ///
    /// Env scoping: production matches token accounts WITHOUT a ".sandbox"
    /// suffix; sandbox matches only those WITH it. Legacy un-suffixed tokens
    /// therefore read as production — acceptable, since the cleanup path
    /// retires them.
    func allAccessTokenTags() -> [String] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecReturnAttributes as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        if Self.useICloudKeychain {
            query[kSecAttrSynchronizable as String] = kCFBooleanTrue as Any
        }
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { return [] }
        let suffix = PlaidEnvironment.current.keychainSuffix
        return items
            .compactMap { $0[kSecAttrAccount as String] as? String }
            .filter { $0.hasPrefix(Self.accessTokenAccountPrefix) }
            .filter { tag in
                // Sandbox: only ".sandbox"-suffixed. Production: anything not
                // suffixed with ".sandbox" (covers legacy un-suffixed tokens).
                suffix.isEmpty ? !tag.hasSuffix(".sandbox") : tag.hasSuffix(suffix)
            }
    }

    /// Recovers the `plaid_connection.id` encoded in a token account key,
    /// tolerating the optional environment suffix. Inverse of `keychainTag`.
    static func connectionID(fromTag tag: String) -> UUID? {
        guard tag.hasPrefix(accessTokenAccountPrefix) else { return nil }
        var body = String(tag.dropFirst(accessTokenAccountPrefix.count))
        if let dot = body.firstIndex(of: ".") { body = String(body[..<dot]) }
        return UUID(uuidString: body)
    }

    // MARK: - Public API

    func saveCredentials(_ credentials: PlaidCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        guard let string = String(data: data, encoding: .utf8) else {
            throw AppError.validationFailed("Could not encode credentials")
        }
        try set(string, account: Self.credentialsAccount)
        UserDefaults.standard.set(true, forKey: Self.credentialsExistFlag)
        // Clear out legacy split items if they're hanging around from an
        // earlier version of Cedar. SecItemDelete doesn't require an ACL
        // prompt — the OS just removes the item.
        delete(account: "cedar.plaid.client_id")
        delete(account: "cedar.plaid.secret")
    }

    func getCredentials() -> PlaidCredentials? {
        guard let string = get(account: Self.credentialsAccount),
              let data = string.data(using: .utf8),
              let creds = try? JSONDecoder().decode(PlaidCredentials.self, from: data)
        else { return nil }
        return creds
    }

    func saveAccessToken(_ value: String, keychainTag: String) throws {
        try set(value, account: keychainTag)
    }

    func getAccessToken(keychainTag: String) -> String? {
        get(account: keychainTag)
    }

    /// Access-token read that distinguishes "no such item" from "the keychain
    /// refused us". Callers that surface an error to the user should prefer
    /// this over `getAccessToken` — the two cases need different advice
    /// (re-link vs. unlock/allow), and `.failed` carries the OSStatus.
    func accessTokenLookup(keychainTag: String) -> KeychainLookup {
        lookup(account: keychainTag)
    }

    func deleteAccessToken(keychainTag: String) {
        delete(account: keychainTag)
    }

    /// Removes the shared credentials blob. Per-connection access tokens
    /// must be cleared separately via `deleteAccessToken`.
    func deleteCredentials() {
        delete(account: Self.credentialsAccount)
        UserDefaults.standard.set(false, forKey: Self.credentialsExistFlag)
    }

    /// Whether the user has previously saved Plaid keys. Answered from
    /// UserDefaults (no Keychain read, no ACL prompt) so the UI can hint
    /// "saved" without paying the prompt cost.
    var hasCredentials: Bool {
        UserDefaults.standard.bool(forKey: Self.credentialsExistFlag)
    }

    // MARK: - Keychain primitives

    // iCloud Keychain sync requires the app to be signed with a real Team
    // ID and the matching `keychain-access-groups` / iCloud entitlement.
    // Debug builds are signed ad-hoc ("Sign to Run Locally"), where
    // requesting `kSecAttrSynchronizable = true` fails with
    // `errSecMissingEntitlement` (-34018). So: Debug → local Keychain,
    // Release → iCloud. The two namespaces don't collide (the
    // synchronizable flag is part of item identity), so a Debug-saved
    // credential is invisible to Release and vice versa — that's the
    // intentional separation.
    private static let useICloudKeychain: Bool = {
        #if DEBUG
        return false
        #else
        return true
        #endif
    }()

    private func baseQuery(account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
        ]
        if Self.useICloudKeychain {
            query[kSecAttrSynchronizable as String] = kCFBooleanTrue as Any
        }
        return query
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
        if case .found(let value) = lookup(account: account) { return value }
        return nil
    }

    /// `get` with the failure reason preserved. `SecItemCopyMatching` fails
    /// for reasons that are nothing like "absent" — a locked keychain, a
    /// dismissed ACL prompt, a missing entitlement — and collapsing them all
    /// into `nil` turns every one of them into a misleading "not found".
    private func lookup(account: String) -> KeychainLookup {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data,
                  let value = String(data: data, encoding: .utf8)
            else { return .failed(errSecDecode) }
            return .found(value)
        case errSecItemNotFound:
            return .absent
        default:
            return .failed(status)
        }
    }

    private func delete(account: String) {
        let query = baseQuery(account: account)
        SecItemDelete(query as CFDictionary)
    }

    private static func keychainError(_ status: OSStatus) -> NSError {
        let base = (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error"
        // Include the OSStatus so the user (and future me) can look up the
        // failure mode without rebuilding. -34018 = missing entitlement,
        // -25300 = item not found, etc.
        let message = "\(base) (OSStatus \(status))"
        return NSError(
            domain: "com.oceanchen.Cedar.PlaidKeychain",
            code: Int(status),
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

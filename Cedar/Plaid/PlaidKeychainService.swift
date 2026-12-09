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
/// the user's iCloud Keychain. Each item is `kSecClassGenericPassword` in the
/// data protection keychain with `kSecAttrSynchronizable = true`, so
/// credentials follow the user between devices — see the note above
/// `syncedNamespace` for why that choice is spelled out twice over.
///
/// Access tokens are scoped per `plaid_connection.id` using the keychainTag
/// stored alongside the row, so disconnecting one institution removes only
/// that institution's token.
struct PlaidKeychainService {

    // MARK: - Account key scheme

    /// Combined client_id + secret blob. Stored as a single Keychain item
    /// (JSON-encoded `PlaidCredentials`) so opening the credentials sheet
    /// reads ONE item, not two — halving the reads that can stall on a locked
    /// keychain, and (for items still in the pre-migration file-based
    /// keychain) halving the ACL prompts.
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
        // Both namespaces, unioned: a token written before the data protection
        // migration is still a live Plaid Item, and missing it here would make
        // orphan detection offer to re-Link a bank Cedar can already reach.
        accessTokenTags(in: [Self.syncedNamespace, Self.legacyNamespace])
    }

    /// Whether the iCloud Keychain holds an access token for the current
    /// environment. On a device with an empty ledger, that means a bank was
    /// linked somewhere else: Cedar is set up on another device. Only the
    /// synced namespace counts. A token left in this Mac's own login keychain
    /// by an older, unsigned Cedar says nothing about other devices.
    /// Attributes only, so it never prompts.
    func hasSyncedAccessTokens() -> Bool {
        !accessTokenTags(in: [Self.syncedNamespace]).isEmpty
    }

    private func accessTokenTags(in namespaces: [[String: Any]]) -> [String] {
        let suffix = PlaidEnvironment.current.keychainSuffix
        var accounts: Set<String> = []
        for namespace in namespaces {
            var query = self.query(account: nil, in: namespace)
            query[kSecReturnAttributes as String] = kCFBooleanTrue as Any
            query[kSecMatchLimit as String] = kSecMatchLimitAll
            var result: AnyObject?
            guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
                  let items = result as? [[String: Any]]
            else { continue }
            accounts.formUnion(items.compactMap { $0[kSecAttrAccount as String] as? String })
        }
        return accounts
            .filter { $0.hasPrefix(Self.accessTokenAccountPrefix) }
            .filter { tag in
                // Sandbox: only ".sandbox"-suffixed. Production: anything not
                // suffixed with ".sandbox" (covers legacy un-suffixed tokens).
                suffix.isEmpty ? !tag.hasSuffix(".sandbox") : tag.hasSuffix(suffix)
            }
            .sorted()
    }

    /// Copies every Cedar secret still living in the pre-migration file-based
    /// keychain into the synced one, so the user's other devices can see it.
    /// Returns the number of items copied.
    ///
    /// The read path in `lookup` already copies items forward, but only for an
    /// item something happens to read — credentials when the sheet opens, an
    /// access token when that bank syncs. A device that has never done either
    /// sees nothing, which is exactly the state a freshly installed iPhone is
    /// in: it cannot read what it cannot see. So the Mac has to push, eagerly,
    /// at launch.
    ///
    /// Idempotent and non-destructive. Items already present in the synced
    /// namespace are skipped without reading their data (attribute-only
    /// queries raise no ACL prompt), and the file-based original is always
    /// left in place — a Plaid access token is not re-derivable, and the cost
    /// of a stale duplicate is far below the cost of a lost token.
    @discardableResult
    func migrateLegacyItemsToSyncedKeychain() -> Int {
        var enumerate = query(account: nil, in: Self.legacyNamespace)
        enumerate[kSecReturnAttributes as String] = kCFBooleanTrue as Any
        enumerate[kSecMatchLimit as String] = kSecMatchLimitAll

        var result: AnyObject?
        guard SecItemCopyMatching(enumerate as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]]
        else { return 0 }

        var copied = 0
        var alreadySynced = 0
        var failures: [(String, OSStatus)] = []
        for account in items.compactMap({ $0[kSecAttrAccount as String] as? String }) {
            // Already synced — skip before touching any item's data.
            var probe = baseQuery(account: account)
            probe[kSecReturnAttributes as String] = kCFBooleanTrue as Any
            probe[kSecMatchLimit as String] = kSecMatchLimitOne
            if SecItemCopyMatching(probe as CFDictionary, nil) == errSecSuccess {
                alreadySynced += 1
                continue
            }

            guard case .found(let value) = lookup(query: legacyBaseQuery(account: account)),
                  let data = value.data(using: .utf8)
            else { continue }
            let status = write(data, query: baseQuery(account: account))
            if status == errSecSuccess { copied += 1 } else { failures.append((account, status)) }
        }

        // Whether this device may write iCloud-synced Keychain items is a
        // property of how it was signed, and it fails silently — the items
        // simply never appear on the other device. Say so here rather than
        // leaving it to be inferred from an empty screen on the iPhone.
        if copied > 0 || !failures.isEmpty {
            print("[Cedar] Keychain sync migration: \(copied) copied, "
                + "\(alreadySynced) already synced, \(failures.count) failed")
            for (account, status) in failures {
                let reason = (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error"
                print("[Cedar]   \(account) → \(reason) (OSStatus \(status))"
                    + (status == errSecMissingEntitlement
                       ? " — this build cannot write iCloud-synced items" : ""))
            }
        }
        return copied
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

    // Cedar keeps its Plaid secrets in the DATA PROTECTION keychain with
    // `kSecAttrSynchronizable = true`, so they follow the user's Apple ID to
    // every device. That is what lets the iPhone build reuse the Mac's
    // credentials and access tokens instead of Linking each bank a second
    // time — a fresh Link burns a Plaid Item slot, which costs real money
    // under BYOK.
    //
    // Per TN3137, `SecItem` picks its implementation from the query itself:
    // pass either `kSecUseDataProtectionKeychain` or `kSecAttrSynchronizable`
    // and it talks to the data protection keychain; pass neither and it talks
    // to the legacy file-based one. Both keys are set explicitly below rather
    // than leaning on the synchronizable flag alone, because which keychain
    // is addressed is load-bearing and shouldn't be an implicit side effect.
    //
    // Cedar used to write to the file-based keychain in DEBUG builds, back
    // when those were ad-hoc signed ("Sign to Run Locally") and requesting
    // synchronizable failed with `errSecMissingEntitlement` (-34018). Both
    // targets now sign with a real team, so that split is gone. Items written
    // under it are still on disk though, and the synchronizable flag is part
    // of item identity — so they are invisible to the queries above. Hence
    // `legacyNamespace` and the read/delete fallbacks below: no token is
    // stranded, and none is deleted to accomplish that.

    /// Attributes identifying the data protection keychain, iCloud-synced.
    /// The namespace Cedar writes to.
    /// Computed, not stored: `[String: Any]` isn't `Sendable`, so a static
    /// `let` of one is rejected under strict concurrency.
    private static var syncedNamespace: [String: Any] { [
        kSecUseDataProtectionKeychain as String: kCFBooleanTrue as Any,
        kSecAttrSynchronizable as String: kCFBooleanTrue as Any,
    ] }

    /// Attributes identifying the pre-migration file-based keychain — namely
    /// none at all, which is exactly what routes `SecItem` there. Read from
    /// and deleted from, never written to except as an entitlement fallback.
    private static var legacyNamespace: [String: Any] { [:] }

    /// A query for `account` (or, when nil, every Cedar item) in `namespace`.
    private func query(account: String?, in namespace: [String: Any]) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
        ]
        if let account { query[kSecAttrAccount as String] = account }
        return query.merging(namespace) { _, replacement in replacement }
    }

    private func baseQuery(account: String) -> [String: Any] {
        query(account: account, in: Self.syncedNamespace)
    }

    private func legacyBaseQuery(account: String) -> [String: Any] {
        query(account: account, in: Self.legacyNamespace)
    }

    private func set(_ value: String, account: String) throws {
        guard let data = value.data(using: .utf8) else {
            throw AppError.validationFailed("Could not encode keychain value")
        }
        let status = write(data, query: baseQuery(account: account))
        if status == errSecSuccess { return }
        guard status == errSecMissingEntitlement else {
            throw AppError.databaseError(Self.keychainError(status))
        }
        // Signed without the entitlement the data protection keychain needs —
        // a free personal team, or a signing setup that has come loose. The
        // file-based keychain still works there, and that is precisely how
        // Cedar behaved before this change, so degrade to it rather than
        // failing the save: the worst case is the old behaviour, not a broken
        // app. Such an item stays device-local until signing is fixed, at
        // which point the read path copies it forward.
        let fallback = write(data, query: legacyBaseQuery(account: account))
        guard fallback == errSecSuccess else {
            throw AppError.databaseError(Self.keychainError(fallback))
        }
    }

    /// Update-then-insert against a single namespace. Returns the `OSStatus`
    /// instead of throwing so `set` can branch on `errSecMissingEntitlement`.
    private func write(_ data: Data, query: [String: Any]) -> OSStatus {
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        var insert = query
        insert[kSecValueData as String] = data
        return SecItemAdd(insert as CFDictionary, nil)
    }

    private func get(account: String) -> String? {
        if case .found(let value) = lookup(account: account) { return value }
        return nil
    }

    /// `get` with the failure reason preserved. `SecItemCopyMatching` fails
    /// for reasons that are nothing like "absent" — a locked keychain, a
    /// dismissed ACL prompt, a missing entitlement — and collapsing them all
    /// into `nil` turns every one of them into a misleading "not found".
    ///
    /// Falls back to the pre-migration namespace on a miss, and copies any
    /// item found there forward so it reaches the user's other devices. The
    /// original is deliberately left in place: a Plaid access token is not
    /// re-derivable, and moving one is a worse trade than leaving a duplicate.
    private func lookup(account: String) -> KeychainLookup {
        let primary = lookup(query: baseQuery(account: account))
        guard case .absent = primary else { return primary }

        let legacy = lookup(query: legacyBaseQuery(account: account))
        switch legacy {
        case .found(let value):
            // Best effort — the value is already in hand either way.
            if let data = value.data(using: .utf8) {
                _ = write(data, query: baseQuery(account: account))
            }
            return legacy
        case .failed:
            // "Absent from the synced namespace, refused by the legacy one"
            // is a refusal, not an absence. Reporting it as `.absent` would
            // tell the user to re-link a bank whose token is sitting right
            // there behind a locked keychain.
            return legacy
        case .absent:
            return primary
        }
    }

    private func lookup(query: [String: Any]) -> KeychainLookup {
        var query = query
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
        SecItemDelete(baseQuery(account: account) as CFDictionary)
        // The pre-migration copy too, or the read fallback would resurrect a
        // token the user just disconnected.
        SecItemDelete(legacyBaseQuery(account: account) as CFDictionary)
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

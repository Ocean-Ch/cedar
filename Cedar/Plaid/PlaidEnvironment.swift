import Foundation

/// Resolves the Plaid runtime environment from the `CEDAR_PLAID_ENV` scheme
/// variable. Sandbox is a developer-only mode (per spec) that stays fully
/// isolated from real data: it targets Plaid's sandbox host AND a separate
/// on-disk database + Keychain namespace, so a developer can connect test
/// banks without touching production connections, transactions, or keys.
///
/// Anything other than `sandbox` — including the variable being unset —
/// resolves to `.production`, which keeps the original database filename and
/// Keychain accounts so existing installs are found unchanged.
enum PlaidEnvironment {
    case production
    case sandbox

    /// Read once at first use. Process-wide and immutable for the run, which
    /// is what makes it safe to bake into values persisted per environment
    /// (the database file, Keychain accounts) — they never change underfoot.
    static let current: PlaidEnvironment = {
        let raw = ProcessInfo.processInfo.environment["CEDAR_PLAID_ENV"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return raw == "sandbox" ? .sandbox : .production
    }()

    /// Plaid REST API host.
    var apiHost: String {
        switch self {
        case .production: return "production.plaid.com"
        case .sandbox: return "sandbox.plaid.com"
        }
    }

    /// On-disk SQLite filename. Sandbox uses a separate file so test data
    /// never lands in the production ledger; production keeps the original
    /// name so an existing database is opened unchanged.
    var databaseFileName: String {
        switch self {
        case .production: return "cedar.sqlite"
        case .sandbox: return "cedar-sandbox.sqlite"
        }
    }

    /// Suffix appended to the *fixed-name* Keychain accounts (the shared
    /// credentials blob and its existence flag) so sandbox keys never
    /// overwrite production keys. Empty for production keeps existing items
    /// addressable. Per-connection access tokens are already UUID-unique and
    /// live in env-specific databases, so they need no suffix.
    var keychainSuffix: String {
        switch self {
        case .production: return ""
        case .sandbox: return ".sandbox"
        }
    }
}

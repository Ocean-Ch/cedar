import Foundation

/// Resolves the Plaid runtime environment from the `CEDAR_PLAID_ENV` scheme
/// variable. Sandbox and mock are developer-only modes (per spec) that stay
/// fully isolated from real data: each targets its own on-disk database +
/// Keychain namespace, so a developer can connect test banks (sandbox) or load
/// synthetic demo data (mock) without touching production connections,
/// transactions, or keys.
///
/// • `sandbox` → Plaid's sandbox host + `cedar-sandbox.sqlite`.
/// • `mock`    → synthetic multi-currency demo data seeded into
///   `cedar-mock.sqlite` (see `MockDataSeeder`). No live Plaid data.
///
/// Anything else — including the variable being unset, and every Release
/// build — resolves to `.production`, which keeps the original database filename and Keychain
/// accounts so existing installs are found unchanged.
enum PlaidEnvironment {
    case production
    case sandbox
    case mock

    /// Read once at first use. Process-wide and immutable for the run, which
    /// is what makes it safe to bake into values persisted per environment
    /// (the database file, Keychain accounts) — they never change underfoot.
    ///
    /// Release builds — the ones handed out as a download — are always
    /// production: the variable isn't read at all, so a stray environment
    /// can't point someone's app at an empty sandbox or mock database.
    static let current: PlaidEnvironment = {
        #if DEBUG
        let raw = ProcessInfo.processInfo.environment["CEDAR_PLAID_ENV"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch raw {
        case "sandbox": return .sandbox
        case "mock":    return .mock
        default:        return .production
        }
        #else
        return .production
        #endif
    }()

    /// Short lowercase label for diagnostics (e.g. the DebugServer `/health`).
    var name: String {
        switch self {
        case .production: return "production"
        case .sandbox:    return "sandbox"
        case .mock:       return "mock"
        }
    }

    /// Plaid REST API host. Mock never talks to Plaid, but if a stray call is
    /// ever made it points at the sandbox host so production data is untouched.
    var apiHost: String {
        switch self {
        case .production:      return "production.plaid.com"
        case .sandbox, .mock:  return "sandbox.plaid.com"
        }
    }

    /// On-disk SQLite filename. Sandbox and mock each use a separate file so
    /// their data never lands in the production ledger; production keeps the
    /// original name so an existing database is opened unchanged.
    var databaseFileName: String {
        #if DEBUG
        // A second mock or sandbox instance on one Mac (e.g. checking iCloud
        // sync between two "devices") needs its own file. Never production.
        if self != .production,
           let override = ProcessInfo.processInfo.environment["CEDAR_DB_FILE"], !override.isEmpty {
            return override
        }
        #endif
        switch self {
        case .production: return "cedar.sqlite"
        case .sandbox:    return "cedar-sandbox.sqlite"
        case .mock:       return "cedar-mock.sqlite"
        }
    }

    /// The iCloud zone this environment's ledger syncs through. One per
    /// environment, so demo and sandbox rows never reach the real ledger.
    var syncZoneName: String {
        #if DEBUG
        if self != .production,
           let override = ProcessInfo.processInfo.environment["CEDAR_SYNC_ZONE"], !override.isEmpty {
            return override
        }
        #endif
        return "Ledger-\(name)"
    }

    /// Suffix appended to the *fixed-name* Keychain accounts (the shared
    /// credentials blob and its existence flag) so non-production keys never
    /// overwrite production keys. Empty for production keeps existing items
    /// addressable. Per-connection access tokens are already UUID-unique and
    /// live in env-specific databases, so they need no suffix.
    var keychainSuffix: String {
        switch self {
        case .production: return ""
        case .sandbox:    return ".sandbox"
        case .mock:       return ".mock"
        }
    }
}

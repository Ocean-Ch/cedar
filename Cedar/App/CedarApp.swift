import SwiftUI
import CoreText

@main
struct CedarApp: App {

    let container: DependencyContainer

    init() {
        let dbURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!.appendingPathComponent(PlaidEnvironment.current.databaseFileName)
        // An on-disk database is not optional for a finance app: the previous
        // in-memory fallback here turned a failed open into silent data loss —
        // on iOS it fired on every launch, because Application Support does not
        // exist yet, so nothing the user entered ever persisted. `make(atPath:)`
        // now creates that directory, leaving only genuinely unrecoverable
        // failures (no disk, no permission), which should be loud.
        let db = try! AppDatabase.make(atPath: dbURL.path)
        container = DependencyContainer(db: db)
        // Force-touch the theme manager + preferences so their inits run and
        // the static mirrors (`Theme.current`, `AppPreferences.displayCurrencyCode`)
        // match the user's persisted choices before the first view renders.
        _ = container.themeManager
        _ = container.preferences
        // Push any Plaid secret still in the pre-migration file-based keychain
        // into the synced one, so a second device can see it at all. Cheap and
        // idempotent: attribute-only probes, and a no-op once everything has
        // moved (and always, on iOS, which has no file-based keychain).
        // Skipped in mock mode, which has no Plaid, and when hosting unit
        // tests: a build signed differently (a demo, an ad-hoc test host)
        // would otherwise read every real item, one password prompt each.
        let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if PlaidEnvironment.current != .mock, !isHostingTests {
            container.plaidKeychain.migrateLegacyItemsToSyncedKeychain()
        }
        registerBundleFonts()
        #if DEBUG
        // Seed synthetic multi-currency demo data into the isolated
        // cedar-mock.sqlite when running the Cedar-Mock scheme
        // (CEDAR_PLAID_ENV=mock). No-op on a non-empty database, and never
        // reached for the real `Cedar` scheme.
        if PlaidEnvironment.current == .mock {
            MockDataSeeder(container: container).seedIfEmpty()
        }
        // Read-only introspection API for automated screen verification.
        // No-op unless CEDAR_DEBUG_API is set (the Cedar-Sandbox / Cedar-Mock schemes).
        container.debugServer.startIfEnabled()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            // The app shell diverges by platform: macOS keeps the
            // NavigationSplitView chrome in `ContentView`; iPhone uses a
            // tab-bar shell (`iPhoneRootView`) that follows iOS conventions.
            // Everything below the UI — container, use cases, GRDB — is shared.
            #if os(iOS)
            iPhoneRootView(container: container)
            #else
            ContentView(container: container)
            #endif
        }
    }

    // MARK: - Font registration
    // Loads all .ttf files bundled in Resources/Fonts/ into the process font registry.
    // Required because GENERATE_INFOPLIST_FILE = YES (no hand-edited Info.plist).

    private func registerBundleFonts() {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) else {
            return
        }
        for url in urls {
            var error: Unmanaged<CFError>?
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
            if let err = error?.takeRetainedValue() {
                // Only log in debug builds; not fatal — system font falls back gracefully.
                #if DEBUG
                print("[Cedar] Font registration failed for \(url.lastPathComponent): \(err)")
                #endif
            }
        }
    }
}

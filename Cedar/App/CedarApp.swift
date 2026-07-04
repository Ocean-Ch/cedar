import SwiftUI
import CoreText

@main
struct CedarApp: App {

    let container: DependencyContainer

    init() {
        let dbURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!.appendingPathComponent(PlaidEnvironment.current.databaseFileName)
        let db = (try? AppDatabase.make(atPath: dbURL.path)) ?? (try! AppDatabase.makeInMemory())
        container = DependencyContainer(db: db)
        // Force-touch the theme manager + preferences so their inits run and
        // the static mirrors (`Theme.current`, `AppPreferences.displayCurrencyCode`)
        // match the user's persisted choices before the first view renders.
        _ = container.themeManager
        _ = container.preferences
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

import SwiftUI
import CoreText

@main
struct BudgetAppApp: App {

    init() {
        registerBundleFonts()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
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

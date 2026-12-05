import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Platform
// Cross-platform shims for the handful of places Cedar reaches past SwiftUI into
// AppKit. Feature code calls these instead of `NSPasteboard` / `NSWorkspace` /
// `NSApp` directly, so a single call site serves both macOS and iOS and the
// `#if os(...)` noise stays quarantined here rather than smeared across screens.
//
// Everything below is a like-for-like swap between the AppKit and UIKit API for
// the same user-facing action. Where iOS genuinely has no equivalent (quitting
// the app), the macOS behaviour is preserved and iOS is an intentional no-op.

enum Platform {

    /// Copies a string to the system pasteboard.
    @MainActor
    static func copyToPasteboard(_ string: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #elseif canImport(UIKit)
        UIPasteboard.general.string = string
        #endif
    }

    /// Opens a URL with the system's default handler (browser for http/https).
    /// Main-actor because `UIApplication.shared` is main-actor-isolated; every
    /// caller is UI code, so this costs nothing.
    @MainActor
    static func open(_ url: URL) {
        #if canImport(AppKit)
        NSWorkspace.shared.open(url)
        #elseif canImport(UIKit)
        UIApplication.shared.open(url)
        #endif
    }

    /// Quits the app. macOS terminates; iOS apps don't offer a user-facing
    /// "quit", and the callers that use this already tell the user to relaunch,
    /// so on iOS this is a deliberate no-op.
    @MainActor
    static func quit() {
        #if canImport(AppKit)
        NSApp.terminate(nil)
        #endif
    }

    /// Asks for the silent pushes iCloud sends when another device changes
    /// the ledger, so changes arrive without waiting for the next launch.
    @MainActor
    static func registerForRemoteNotifications() {
        #if canImport(AppKit)
        NSApplication.shared.registerForRemoteNotifications()
        #elseif canImport(UIKit)
        UIApplication.shared.registerForRemoteNotifications()
        #endif
    }

    /// Notification posted when the app returns to the foreground — used to
    /// re-poll external flows (Plaid Hosted Link) that the app can't observe
    /// while the user is away in the browser.
    static var didBecomeActiveNotification: Notification.Name {
        #if canImport(AppKit)
        return NSApplication.didBecomeActiveNotification
        #elseif canImport(UIKit)
        return UIApplication.didBecomeActiveNotification
        #else
        return Notification.Name("Cedar.appDidBecomeActive")
        #endif
    }
}

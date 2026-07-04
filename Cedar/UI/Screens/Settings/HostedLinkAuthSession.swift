import AuthenticationServices
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - HostedLinkAuthSession
// Presents a Plaid Hosted Link URL inside ASWebAuthenticationSession instead of
// kicking the user out to a plain Safari window. This is the piece that makes
// OAuth banks (Chase) actually complete on macOS:
//
//   • It's real Safari under the hood, so Chase accepts it — unlike an embedded
//     WKWebView, which Chase blocks and Plaid has deprecated.
//   • It keeps ONE continuous browser context across the whole hop chain
//     (Plaid hosted page → Chase → cdn.plaid.com/oauth.html → account select),
//     so the Link session resumes and shows accounts. A plain-Safari hand-off
//     loses that continuity, which is why the flow used to dead-end right after
//     the Chase login ("this page does not exist").
//   • It catches the `cedar://` completion callback and returns control to the
//     app, so there's no "close the window and come back" dead-end.
//
// The completion callback only signals *that* the flow finished; the caller
// still reads the public token from /link/token/get.

@MainActor
final class HostedLinkAuthSession: NSObject {

    private var session: ASWebAuthenticationSession?
    private var onComplete: ((URL?) -> Void)?

    // Captured at start() on the main thread and returned as the presentation
    // anchor. `nonisolated(unsafe)` so the nonisolated presentationAnchor
    // callback can read it WITHOUT `MainActor.assumeIsolated`: AppKit queries
    // the anchor off the main thread during session teardown, and asserting
    // main-actor isolation there crashed (libdispatch queue assertion) the
    // instant the flow completed and the window closed.
    // `ASPresentationAnchor` is a typealias for `NSWindow` on macOS and
    // `UIWindow` on iOS, so this one declaration serves both platforms.
    private nonisolated(unsafe) var anchorWindow: ASPresentationAnchor?

    /// Starts the session. Returns `false` if the system declined to present it,
    /// so the caller can fall back to opening the URL in the default browser.
    /// `completion` runs on the main actor with the callback URL when the flow
    /// redirects to the `cedar://` scheme, or `nil` if the user dismissed it or
    /// it failed.
    @discardableResult
    func start(
        url: URL,
        callbackScheme: String,
        completion: @escaping (URL?) -> Void
    ) -> Bool {
        // Grab the anchor now, on the main thread, so presentationAnchor never
        // has to touch the app object (which may be queried off-main during
        // teardown). No window on screen → let the caller fall back to the browser.
        #if canImport(AppKit)
        guard let window = NSApp.keyWindow ?? NSApp.windows.first else { return false }
        #elseif canImport(UIKit)
        guard let window = Self.keyWindow() else { return false }
        #else
        return false
        #endif
        anchorWindow = window
        onComplete = completion
        let session = ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: callbackScheme
        ) { @Sendable [weak self] callbackURL, _ in
            // ASWebAuthenticationSession invokes this on an arbitrary background
            // queue (its XPC connection to SafariLaunchAgent). @Sendable stops
            // Swift inferring @MainActor isolation for this closure — without it,
            // Swift inserts an executor check *at entry* (this class is
            // @MainActor) that traps off-main before we can even hop. Do the
            // main-actor work inside an explicit hop instead.
            Task { @MainActor in
                guard let self else { return }
                self.session = nil
                let handler = self.onComplete
                self.onComplete = nil
                handler?(callbackURL)
            }
        }
        session.presentationContextProvider = self
        // Non-ephemeral so an existing bank login in Safari can carry over.
        session.prefersEphemeralWebBrowserSession = false
        self.session = session
        return session.start()
    }

    #if canImport(UIKit)
    /// The active foreground key window, used as the iOS presentation anchor.
    /// Mirrors the macOS `NSApp.keyWindow` lookup: captured once on the main
    /// thread at start() so the nonisolated anchor callback only reads a stored
    /// reference.
    @MainActor
    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }
    #endif

    /// Cancels an in-flight session (e.g. the user backed out of the flow).
    func cancel() {
        session?.cancel()
        session = nil
        onComplete = nil
    }
}

// MARK: - Presentation anchor

extension HostedLinkAuthSession: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(
        for session: ASWebAuthenticationSession
    ) -> ASPresentationAnchor {
        // Return the window captured at start(); reading the stored reference is
        // safe from any thread (no NSApp access, no main-actor assertion).
        // start() refuses to run without a window and holds the reference for
        // the object's lifetime, so this is always set while a session exists.
        anchorWindow!
    }
}

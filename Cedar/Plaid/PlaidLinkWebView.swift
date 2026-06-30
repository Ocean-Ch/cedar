import SwiftUI
import WebKit

/// SwiftUI wrapper around a `WKWebView` hosting Plaid Link using Plaid's
/// **official webview integration** (not the JS web SDK).
///
/// We load Plaid's hosted `link.html` directly with `isWebview=true` so Link
/// drives OAuth banks (Chase, …) through the *same-window redirect* flow
/// instead of a popup the embedded SDK can't complete. Link talks back to the
/// app via `plaidlink://` URL redirects — `connected`, `exit`, `event` — which
/// the navigation delegate intercepts and cancels. OAuth banks bounce the user
/// to the bank and back to the registered redirect URI; that return navigation
/// is intercepted and the page reloaded with `receivedRedirectUri` so Link can
/// resume and finish.
///
/// See https://plaid.com/docs/link/webview/ and the OAuth guide.
struct PlaidLinkWebView: NSViewRepresentable {

    let linkToken: String
    let onSuccess: (PlaidLinkResult) -> Void
    let onExit: (PlaidLinkExitInfo) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(linkToken: linkToken, onSuccess: onSuccess, onExit: onExit)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        // Chase (and some other banks) reject the bare WKWebView UA because it
        // lacks "Version/x.x Safari/…". A standard Safari UA passes their
        // system-requirements check; the redirect (vs popup) OAuth flow is
        // forced by isWebview=true on the URL, independent of the UA.
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        webView.allowsBackForwardNavigationGestures = false

        webView.load(URLRequest(url: context.coordinator.initializationURL()))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        // The link token is fixed for the lifetime of one Link session, so
        // there's nothing to refresh once the initial load is in flight.
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let linkToken: String
        let onSuccess: (PlaidLinkResult) -> Void
        let onExit: (PlaidLinkExitInfo) -> Void

        init(
            linkToken: String,
            onSuccess: @escaping (PlaidLinkResult) -> Void,
            onExit: @escaping (PlaidLinkExitInfo) -> Void
        ) {
            self.linkToken = linkToken
            self.onSuccess = onSuccess
            self.onExit = onExit
        }

        /// Plaid's hosted Link page. `isWebview`/`isMobile` put Link in the
        /// webview redirect mode; `receivedRedirectUri` is appended only when
        /// resuming after an OAuth bounce. URLComponents percent-encodes the
        /// redirect value, which Plaid requires.
        func initializationURL(receivedRedirectUri: String? = nil) -> URL {
            var components = URLComponents()
            components.scheme = "https"
            components.host = "cdn.plaid.com"
            components.path = "/link/v2/stable/link.html"
            var items = [
                URLQueryItem(name: "token", value: linkToken),
                URLQueryItem(name: "isWebview", value: "true"),
                URLQueryItem(name: "isMobile", value: "true"),
            ]
            if let receivedRedirectUri {
                items.append(URLQueryItem(name: "receivedRedirectUri", value: receivedRedirectUri))
            }
            components.queryItems = items
            return components.url!
        }

        // MARK: Navigation interception

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            // Link → app messages arrive as plaidlink:// redirects.
            if url.scheme == "plaidlink" {
                handlePlaidLinkMessage(url)
                decisionHandler(.cancel)
                return
            }

            // OAuth return: the bank redirects to our registered redirect URI
            // with an oauth_state_id. Reload Link with receivedRedirectUri so it
            // resumes the session and completes.
            if isOAuthReturn(url) {
                decisionHandler(.cancel)
                webView.load(URLRequest(url: initializationURL(receivedRedirectUri: url.absoluteString)))
                return
            }

            // Everything else — the hosted Link page and the bank's own OAuth
            // pages — must navigate in this same web view.
            decisionHandler(.allow)
        }

        /// True only for the bank's post-auth redirect back to our registered
        /// URI. The initial/resume loads of link.html share that host+path but
        /// never carry a top-level oauth_state_id, so they're left alone.
        private func isOAuthReturn(_ url: URL) -> Bool {
            guard url.absoluteString.hasPrefix(PlaidOAuth.redirectURI),
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            else { return false }
            return components.queryItems?.contains(where: { $0.name == "oauth_state_id" }) == true
        }

        /// plaidlink://connected | exit | event — the host is the action and
        /// the query carries the payload.
        private func handlePlaidLinkMessage(_ url: URL) {
            let params = queryItems(of: url)
            switch url.host {
            case "connected":
                let result = PlaidLinkResult(
                    publicToken: params["public_token"] ?? "",
                    // Older hosted builds key the id as institution_type.
                    institutionId: params["institution_id"] ?? params["institution_type"],
                    institutionName: params["institution_name"],
                    // Accounts are re-fetched from /accounts/get downstream, so
                    // the redirect payload doesn't need to carry them.
                    accountIds: []
                )
                Task { @MainActor in self.onSuccess(result) }
            case "exit":
                let info = PlaidLinkExitInfo(
                    errorCode: params["error_code"],
                    errorMessage: params["error_message"]
                )
                Task { @MainActor in self.onExit(info) }
            default:
                break   // "event" and anything else: telemetry only.
            }
        }

        private func queryItems(of url: URL) -> [String: String] {
            guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            else { return [:] }
            return items.reduce(into: [:]) { dict, item in
                if let value = item.value { dict[item.name] = value }
            }
        }

        // Plaid's webview flow shouldn't open popups, but guard anyway: route
        // any auxiliary-window request into this web view so nothing is lost.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}

// MARK: - Bridge payloads

struct PlaidLinkResult: Equatable {
    let publicToken: String
    let institutionId: String?
    let institutionName: String?
    let accountIds: [String]
}

struct PlaidLinkExitInfo: Equatable {
    let errorCode: String?
    let errorMessage: String?

    var didError: Bool { errorCode != nil || errorMessage != nil }
}

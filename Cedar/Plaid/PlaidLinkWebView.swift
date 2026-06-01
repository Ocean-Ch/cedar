import SwiftUI
import WebKit

/// SwiftUI wrapper around a `WKWebView` hosting Plaid Link. Loads
/// `PlaidLink.html` from the bundle with the JS placeholder substituted at
/// load time so the short-lived link token never lives on disk.
///
/// Plaid Link calls back into the app through two WebKit message handlers,
/// `plaidSuccess` and `plaidExit`. Both deliver their payload to the
/// supplied closures on the main actor.
struct PlaidLinkWebView: NSViewRepresentable {

    let linkToken: String
    let onSuccess: (PlaidLinkResult) -> Void
    let onExit: (PlaidLinkExitInfo) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSuccess: onSuccess, onExit: onExit)
    }

    func makeNSView(context: Context) -> WKWebView {
        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: "plaidSuccess")
        userContentController.add(context.coordinator, name: "plaidExit")

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = userContentController
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        // Permit navigation to any host so bank OAuth redirects flow through.
        webView.customUserAgent = nil
        webView.allowsBackForwardNavigationGestures = false

        loadLinkHTML(into: webView)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        // The link token is fixed for the lifetime of one Link session, so
        // there's nothing to refresh once the initial load is in flight.
    }

    private func loadLinkHTML(into webView: WKWebView) {
        guard let url = Bundle.main.url(forResource: "PlaidLink", withExtension: "html"),
              let template = try? String(contentsOf: url, encoding: .utf8)
        else {
            return
        }
        let safeToken = linkToken.replacingOccurrences(of: "\"", with: "")
        let html = template.replacingOccurrences(of: "__PLAID_LINK_TOKEN__", with: safeToken)
        // baseURL https://cdn.plaid.com so the CDN script is treated as
        // same-origin enough for the inline script to talk to it.
        webView.loadHTMLString(html, baseURL: URL(string: "https://cdn.plaid.com"))
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let onSuccess: (PlaidLinkResult) -> Void
        let onExit: (PlaidLinkExitInfo) -> Void

        init(
            onSuccess: @escaping (PlaidLinkResult) -> Void,
            onExit: @escaping (PlaidLinkExitInfo) -> Void
        ) {
            self.onSuccess = onSuccess
            self.onExit = onExit
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard let dict = message.body as? [String: Any] else { return }
            switch message.name {
            case "plaidSuccess":
                let publicToken = dict["public_token"] as? String ?? ""
                let inst = dict["institution"] as? [String: Any]
                let institutionID = inst?["institution_id"] as? String
                let institutionName = inst?["name"] as? String
                let plaidAccounts = (dict["accounts"] as? [[String: Any]]) ?? []
                let accountIDs = plaidAccounts.compactMap { $0["id"] as? String }
                let result = PlaidLinkResult(
                    publicToken: publicToken,
                    institutionId: institutionID,
                    institutionName: institutionName,
                    accountIds: accountIDs
                )
                Task { @MainActor in self.onSuccess(result) }
            case "plaidExit":
                let errDict = dict["error"] as? [String: Any]
                let info = PlaidLinkExitInfo(
                    errorCode: errDict?["error_code"] as? String,
                    errorMessage: errDict?["display_message"] as? String
                        ?? errDict?["error_message"] as? String
                )
                Task { @MainActor in self.onExit(info) }
            default:
                break
            }
        }

        // WKNavigationDelegate's default policy is .allow when no
        // decidePolicyFor method is implemented — bank OAuth bounces through
        // many hosts and we want all of them to pass.

        // Plaid sometimes opens auxiliary windows for OAuth; route them into
        // the same web view so the user sees the full flow.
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

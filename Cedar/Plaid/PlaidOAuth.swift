import Foundation

/// OAuth banks (Chase, Capital One, …) authenticate the user on their own site
/// and then redirect back to a URI that Plaid hosts. Plaid only accepts that URI
/// in a link-token request if the developer has first whitelisted it in their
/// dashboard (Team Settings → API → Allowed redirect URIs).
///
/// This is the single source of truth for that URI. It is referenced by the
/// link-token request, the WebView's redirect interception, and the in-app
/// setup guide so all three can never drift apart.
enum PlaidOAuth {
    /// The redirect URI Cedar registers with Plaid for OAuth handoffs. Plaid's
    /// generic hosted Link page — no app-specific scheme needed because the
    /// WebView itself intercepts the return navigation.
    static let redirectURI = "https://cdn.plaid.com/link/v2/stable/link.html"

    /// Deep link to the dashboard page where the URI above must be whitelisted.
    static let dashboardURL = "https://dashboard.plaid.com/developers/api"

    /// Custom URL scheme Cedar uses as the Hosted Link completion callback.
    /// `ASWebAuthenticationSession` intercepts this scheme to hand control back
    /// to the app the moment the browser flow finishes — no Info.plist URL-type
    /// registration required (the auth session owns the scheme for its lifetime).
    static let callbackScheme = "cedar"

    /// `completion_redirect_uri` handed to Hosted Link. Plaid redirects the
    /// in-browser flow here when it finishes; the auth session catches it and
    /// returns to Cedar. Unlike `redirect_uri`, this needs no dashboard
    /// registration and need not point at a real page.
    static let completionRedirectURI = "\(callbackScheme)://hosted-link-complete"
}

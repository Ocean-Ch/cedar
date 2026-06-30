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
}

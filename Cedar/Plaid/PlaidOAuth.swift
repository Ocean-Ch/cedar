import Foundation

/// Hosted Link completion callback that returns the in-browser Plaid flow to the
/// app: the custom URL scheme `ASWebAuthenticationSession` intercepts, plus the
/// `completion_redirect_uri` handed to Plaid.
enum PlaidOAuth {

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

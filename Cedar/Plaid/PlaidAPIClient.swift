import Foundation

/// Talks to the Plaid REST API directly from the macOS app. The BYOK
/// model means `client_id` and `secret` are pulled from Keychain on each
/// call and sent in the JSON body alongside whichever endpoint-specific
/// fields are required.
///
/// The client is intentionally `async` even though the rest of Cedar is
/// synchronous — networking is the one place where async is unavoidable,
/// and the surface is scoped to this module.
struct PlaidAPIClient {

    /// Base URL for Plaid's REST API. Resolved from `PlaidEnvironment.current`
    /// (driven by the `CEDAR_PLAID_ENV` scheme variable) unless an explicit
    /// `baseURL` is injected for tests. Per spec, the toggle is developer-only
    /// — no UI.
    let baseURL: URL

    private let keychain: PlaidKeychainService
    private let session: URLSession

    init(
        keychain: PlaidKeychainService,
        baseURL: URL? = nil,
        session: URLSession = .shared
    ) {
        self.keychain = keychain
        self.baseURL = baseURL ?? URL(string: "https://\(PlaidEnvironment.current.apiHost)")!
        self.session = session
    }

    // MARK: - Endpoints

    /// Creates a Hosted Link token. Pass `accessToken` to open Link in *update
    /// mode* against an existing Item — used to re-authorize a connection and
    /// grant Cedar a newly-opened account without adding a second Item (so no
    /// extra Plaid slot is consumed). New-connection calls omit it.
    ///
    /// `product` picks what a new Item is created for — `.investments` for a
    /// brokerage. Ignored in update mode, which can't change an Item's products.
    func createLinkToken(
        clientUserID: String,
        accessToken: String? = nil,
        product: PlaidProduct = .transactions
    ) async throws -> CreateLinkTokenResponse {
        let creds = try credentials()
        var body: [String: Any] = [
            "client_id": creds.clientID,
            "secret": creds.secret,
            "client_name": "Cedar",
            "country_codes": ["CA", "US"],
            "language": "en",
            "user": ["client_user_id": clientUserID],
            // Hosted Link: Plaid hosts the whole flow in the user's browser.
            // The response carries a hosted_link_url we open in Safari. This
            // replaces the deprecated webview integration, which OAuth banks
            // (Chase) can no longer complete.
            //
            // No redirect_uri: on desktop, OAuth runs web-to-web and Plaid's
            // own hosted domain owns the redirect that's registered with the
            // bank. redirect_uri is for mobile app-to-app hand-back only;
            // sending one here makes the bank's authorize page reject the
            // mismatched URI ("this part of our site isn't working").
            //
            // completion_redirect_uri: a custom-scheme URL the hosted flow
            // redirects to when it finishes. We present the flow inside
            // ASWebAuthenticationSession, which catches this callback and hands
            // control back to the app — no dashboard registration needed.
            "hosted_link": [
                "completion_redirect_uri": PlaidOAuth.completionRedirectURI,
            ],
        ]
        if let accessToken {
            // Update mode: reference the existing Item instead of creating a
            // new one. `products` must be omitted — update mode can't request
            // new products, and sending them alongside access_token is
            // rejected. `update.account_selection_enabled` re-presents the
            // bank's account picker so the user can grant a newly-opened
            // account; for OAuth banks (Chase) it's always on, but we set it so
            // non-OAuth institutions get the picker too.
            body["access_token"] = accessToken
            body["update"] = ["account_selection_enabled": true]
        } else {
            body["products"] = [product.rawValue]
        }
        return try await post("/link/token/create", body: body)
    }

    /// Polls the result of a Hosted Link session. The user runs the whole flow
    /// in their browser, so Cedar can only learn the outcome by reading the
    /// session record here. Returns `.success` once an Item was added,
    /// `.failed` if the session ended in an exit/institution error, and
    /// `.pending` while the browser flow is still going. Results stay available
    /// for six hours after completion.
    ///
    /// Note the public token lives at `link_sessions[].results.item_add_results`
    /// — there is no top-level `results` object, so an earlier top-level decode
    /// would never see a success and polled forever.
    func getLinkTokenResult(linkToken: String) async throws -> HostedLinkOutcome {
        let creds = try credentials()
        let body: [String: Any] = [
            "client_id": creds.clientID,
            "secret": creds.secret,
            "link_token": linkToken,
        ]
        let response: GetLinkTokenResponse = try await post("/link/token/get", body: body)
        let sessions = response.link_sessions ?? []

        #if DEBUG
        let exitCodes = sessions.compactMap { $0.exit?.error?.error_code }
        let itemCounts = sessions.map { $0.results?.item_add_results?.count ?? 0 }
        let onSuccess = sessions.contains { $0.on_success?.public_token != nil }
        print("[HostedLink] /link/token/get → \(sessions.count) session(s), "
            + "items=\(itemCounts), on_success=\(onSuccess), exits=\(exitCodes)")
        #endif

        // A success anywhere wins — the user may have retried after an exit.
        // Prefer the modern results.item_add_results; fall back to the
        // deprecated on_success, which Hosted Link still populates today.
        for session in sessions {
            if let item = session.results?.item_add_results?.first,
               let publicToken = item.public_token {
                return .success(
                    publicToken: publicToken,
                    institutionId: item.institution?.institution_id,
                    institutionName: item.institution?.name
                )
            }
            if let publicToken = session.on_success?.public_token {
                let institution = session.on_success?.metadata?.institution
                return .success(
                    publicToken: publicToken,
                    institutionId: institution?.institution_id,
                    institutionName: institution?.name
                )
            }
        }

        // No Item added. If the latest session recorded an exit *with* an error,
        // stop and surface it rather than polling forever. An exit with no error
        // is a plain user cancel (message nil → end quietly). A session the user
        // abandoned mid-OAuth on the bank's own page has no exit recorded yet,
        // so it correctly reads as `.pending`.
        if let exit = sessions.compactMap(\.exit).last {
            guard let error = exit.error else { return .failed(message: nil) }
            return .failed(message:
                error.display_message
                ?? error.error_message
                ?? "Your bank couldn't finish the connection. Please try again.")
        }

        return .pending
    }

    func exchangePublicToken(_ publicToken: String) async throws -> ExchangePublicTokenResponse {
        let creds = try credentials()
        let body: [String: Any] = [
            "client_id": creds.clientID,
            "secret": creds.secret,
            "public_token": publicToken,
        ]
        return try await post("/item/public_token/exchange", body: body)
    }

    /// Best-effort human name for an institution id (e.g. `ins_109511` →
    /// "Tartan Bank"). Used when rebuilding a connection from a recovered
    /// token, where Plaid Link metadata (which normally carries the name) is
    /// long gone. Returns nil on any failure so callers fall back gracefully.
    func institutionName(institutionId: String) async -> String? {
        guard let creds = try? credentials() else { return nil }
        let body: [String: Any] = [
            "client_id": creds.clientID,
            "secret": creds.secret,
            "institution_id": institutionId,
            "country_codes": ["CA", "US"],
        ]
        let response: GetInstitutionResponse? = try? await post("/institutions/get_by_id", body: body)
        return response?.institution.name
    }

    func getAccounts(accessToken: String) async throws -> GetAccountsResponse {
        let creds = try credentials()
        let body: [String: Any] = [
            "client_id": creds.clientID,
            "secret": creds.secret,
            "access_token": accessToken,
        ]
        return try await post("/accounts/get", body: body)
    }

    /// Current positions for every investment account on the Item, with the
    /// securities they reference and each account's balance. Covered by the
    /// Item's Investments Holdings subscription (billed monthly per Item, not
    /// per call), so calling it on every sync costs nothing extra. Only call
    /// it on an Item that already has `investments` — on any other Item it
    /// would add the product and start that subscription.
    func getInvestmentHoldings(accessToken: String) async throws -> InvestmentHoldingsResponse {
        let creds = try credentials()
        let body: [String: Any] = [
            "client_id": creds.clientID,
            "secret": creds.secret,
            "access_token": accessToken,
        ]
        return try await post("/investments/holdings/get", body: body)
    }

    /// Tells Plaid to delete the Item entirely. Frees the Trial-plan
    /// quota slot the Item was holding and invalidates the access token.
    /// Called by Disconnect — failures are tolerated by the caller so
    /// that a network blip doesn't strand the user mid-disconnect.
    func removeItem(accessToken: String) async throws {
        let creds = try credentials()
        let body: [String: Any] = [
            "client_id": creds.clientID,
            "secret": creds.secret,
            "access_token": accessToken,
        ]
        let _: RemoveItemResponse = try await post("/item/remove", body: body)
    }

    func syncTransactions(
        accessToken: String,
        cursor: String?,
        count: Int = 100
    ) async throws -> SyncTransactionsResponse {
        let creds = try credentials()
        var body: [String: Any] = [
            "client_id": creds.clientID,
            "secret": creds.secret,
            "access_token": accessToken,
            "count": count,
        ]
        if let cursor, !cursor.isEmpty {
            body["cursor"] = cursor
        }
        return try await post("/transactions/sync", body: body)
    }

    // MARK: - Plumbing

    private func credentials() throws -> PlaidCredentials {
        guard let creds = keychain.getCredentials(),
              !creds.clientID.isEmpty,
              !creds.secret.isEmpty
        else {
            throw AppError.validationFailed("Plaid credentials are not configured")
        }
        return creds
    }

    private func post<T: Decodable>(_ path: String, body: [String: Any]) async throws -> T {
        let url = baseURL.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw PlaidAPIError.network(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw PlaidAPIError.invalidResponse
        }

        if (200..<300).contains(http.statusCode) {
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                return try decoder.decode(T.self, from: data)
            } catch {
                throw PlaidAPIError.decoding(error)
            }
        }

        // Plaid error envelope is consistent across endpoints
        let plaidErr = try? JSONDecoder().decode(PlaidErrorBody.self, from: data)
        throw PlaidAPIError.api(
            statusCode: http.statusCode,
            code: plaidErr?.error_code,
            type: plaidErr?.error_type,
            message: plaidErr?.error_message ?? "Plaid request failed (\(http.statusCode))"
        )
    }
}

// MARK: - Response models

struct CreateLinkTokenResponse: Decodable {
    let link_token: String
    let expiration: String?
    /// Present when the token was created with `hosted_link`. The URL the user
    /// opens in their browser to run the Plaid-hosted Link flow.
    let hosted_link_url: String?
}

/// Outcome of polling `/link/token/get` for a Hosted Link session.
enum HostedLinkOutcome {
    /// The browser flow is still running — keep polling.
    case pending
    /// The user finished; carries the public token + institution metadata.
    case success(publicToken: String, institutionId: String?, institutionName: String?)
    /// The session ended without adding an Item. `message` is a user-facing
    /// reason when Plaid recorded one, or nil for a plain user cancel.
    case failed(message: String?)
}

struct GetLinkTokenResponse: Decodable {
    /// One entry per Link attempt on this token. Cedar opens a single session,
    /// but the user can retry in the browser, so more than one may appear.
    let link_sessions: [LinkSession]?
}

struct LinkSession: Decodable {
    let link_session_id: String?
    let finished_at: String?
    let results: LinkSessionResults?
    /// Deprecated in favour of `results.item_add_results`, but Hosted Link
    /// still populates it — read as a fallback so a completed session is never
    /// missed.
    let on_success: LinkSessionOnSuccess?
    /// Present when the session ended without a linked Item (exit or error).
    let exit: LinkSessionExit?
}

struct LinkSessionResults: Decodable {
    /// One entry per Item added in the session (Multi-Item Link yields more
    /// than one; Cedar adds a single Item per session and reads the first).
    let item_add_results: [ItemAddResult]?
}

struct LinkSessionOnSuccess: Decodable {
    let public_token: String?
    let metadata: LinkSessionMetadata?
}

struct LinkSessionMetadata: Decodable {
    let institution: PlaidLinkInstitution?
}

struct LinkSessionExit: Decodable {
    let error: LinkSessionExitError?
    let exit_status: String?
}

struct LinkSessionExitError: Decodable {
    let error_type: String?
    let error_code: String?
    let error_message: String?
    let display_message: String?
}

struct ItemAddResult: Decodable {
    let public_token: String?
    /// Nested object — NOT flat `institution_id` / `institution_name` fields.
    let institution: PlaidLinkInstitution?
}

struct PlaidLinkInstitution: Decodable {
    let institution_id: String?
    let name: String?
}

struct ExchangePublicTokenResponse: Decodable {
    let access_token: String
    let item_id: String
}

struct GetAccountsResponse: Decodable {
    let accounts: [PlaidAccount]
    let item: PlaidItem
}

struct GetInstitutionResponse: Decodable {
    let institution: PlaidInstitution
}

struct PlaidInstitution: Decodable {
    let institution_id: String
    let name: String
}

struct PlaidItem: Decodable {
    let item_id: String
    let institution_id: String?
    /// Products added to the Item. Usually equal to `billed_products`; both are
    /// read so a product counts as present if either list carries it.
    var products: [String]? = nil
    var billed_products: [String]? = nil

    /// Whether the Item already has `product`, so calling that product's
    /// endpoints won't add it (and a new subscription) as a side effect.
    func has(_ product: PlaidProduct) -> Bool {
        (products ?? []).contains(product.rawValue)
            || (billed_products ?? []).contains(product.rawValue)
    }
}

struct InvestmentHoldingsResponse: Decodable {
    let accounts: [PlaidAccount]
    let holdings: [PlaidHolding]
    let securities: [PlaidSecurity]
}

/// One position in an investment account. `institution_value` is the
/// brokerage's own valuation (quantity × its last price).
struct PlaidHolding: Decodable {
    let account_id: String
    let security_id: String
    let quantity: Double
    let institution_price: Double
    let institution_value: Double
    let cost_basis: Double?
    let iso_currency_code: String?
    let institution_price_as_of: String?
}

/// Security details shared by every holding that references it.
struct PlaidSecurity: Decodable {
    let security_id: String
    let name: String?
    let ticker_symbol: String?
    /// cash, cryptocurrency, derivative, equity, etf, fixed income, loan,
    /// mutual fund, other.
    let type: String?
    let iso_currency_code: String?
}

struct PlaidAccount: Decodable {
    let account_id: String
    let name: String
    let mask: String?
    let type: String
    let subtype: String?
    let balances: PlaidBalances
}

struct PlaidBalances: Decodable {
    let current: Double?
    let available: Double?
    let iso_currency_code: String?
}

struct SyncTransactionsResponse: Decodable {
    let added: [PlaidTransaction]
    let modified: [PlaidTransaction]
    let removed: [PlaidRemovedTransaction]
    let next_cursor: String
    let has_more: Bool
}

struct PlaidTransaction: Decodable {
    let transaction_id: String
    let account_id: String
    let amount: Double
    let iso_currency_code: String?
    let date: String
    let authorized_date: String?
    let name: String
    let merchant_name: String?
    let pending: Bool
    /// When a pending transaction posts, Plaid re-issues it under a new
    /// `transaction_id` and sets this to the pending row's old id. The sync
    /// engine uses it to reconcile the two into one row (see `applyPage`).
    let pending_transaction_id: String?
    let category: [String]?
    let personal_finance_category: PlaidPersonalFinanceCategory?
}

/// Plaid's modern transaction taxonomy. `detailed` is the most specific
/// label (e.g. `LOAN_PAYMENTS_CREDIT_CARD_PAYMENT`,
/// `TRANSFER_IN_ACCOUNT_TRANSFER`); `primary` is its top-level group.
struct PlaidPersonalFinanceCategory: Decodable {
    let primary: String?
    let detailed: String?
}

struct PlaidRemovedTransaction: Decodable {
    let transaction_id: String
    let account_id: String?
}

struct RemoveItemResponse: Decodable {
    let request_id: String?
}

// MARK: - Errors

private struct PlaidErrorBody: Decodable {
    let error_type: String?
    let error_code: String?
    let error_message: String?
}

enum PlaidAPIError: Error, LocalizedError {
    case network(Error)
    case invalidResponse
    case decoding(Error)
    case api(statusCode: Int, code: String?, type: String?, message: String)

    var errorDescription: String? {
        switch self {
        case .network(let e): return "Network error: \(e.localizedDescription)"
        case .invalidResponse: return "Invalid response from Plaid"
        case .decoding(let e): return "Failed to decode Plaid response: \(e.localizedDescription)"
        case .api(_, _, _, let message): return message
        }
    }

    /// Plaid's error_code for items that need re-auth via Link update mode.
    var isItemLoginRequired: Bool {
        if case .api(_, let code, _, _) = self { return code == "ITEM_LOGIN_REQUIRED" }
        return false
    }

    var isUnauthorized: Bool {
        if case .api(let status, _, _, _) = self { return status == 401 }
        return false
    }

    /// True for Plaid's invalid-keys error, which arrives as HTTP 400 +
    /// `INVALID_API_KEYS` (not 401 — Plaid doesn't use 401 for BYOK
    /// credential rejection). Also covers the generic 401 case for
    /// robustness against future API changes.
    var isInvalidCredentials: Bool {
        if isUnauthorized { return true }
        if case .api(_, let code, _, _) = self {
            return code == "INVALID_API_KEYS"
                || code == "INVALID_CLIENT_ID"
                || code == "INVALID_SECRET"
        }
        return false
    }

    var isRateLimited: Bool {
        if case .api(let status, _, _, _) = self { return status == 429 }
        return false
    }
}

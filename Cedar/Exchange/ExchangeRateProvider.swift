import Foundation

/// Fetches current exchange rates from an external source. Abstracted so the
/// rate source is swappable (and mockable in tests) without touching callers.
protocol ExchangeRateProvider: Sendable {
    /// Latest rates quoted per 1 `base`. Pass an empty `symbols` to fetch every
    /// currency the source supports.
    func fetchLatest(base: String, symbols: [String]) async throws -> [ExchangeRate]
}

/// Default provider: the Frankfurter API (free, no API key, ECB reference
/// data). Only currency codes ever leave the device — never account data —
/// keeping Cedar's local-first posture. Results are cached by the caller so
/// the app keeps working offline from the last successful fetch.
struct FrankfurterExchangeRateProvider: ExchangeRateProvider {
    let baseURL: URL
    private let session: URLSession

    /// `baseURL` is injectable for tests; defaults to the public endpoint.
    init(baseURL: URL? = nil, session: URLSession = .shared) {
        self.baseURL = baseURL ?? URL(string: "https://api.frankfurter.dev/v1")!
        self.session = session
    }

    private struct LatestResponse: Decodable {
        let base: String
        let date: String            // ISO "yyyy-MM-dd"
        let rates: [String: Double]
    }

    func fetchLatest(base: String, symbols: [String]) async throws -> [ExchangeRate] {
        let baseCode = base.uppercased()
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent("latest"),
            resolvingAgainstBaseURL: false
        ) else {
            throw AppError.validationFailed("Invalid exchange-rate URL")
        }
        var query = [URLQueryItem(name: "base", value: baseCode)]
        let wanted = symbols.map { $0.uppercased() }.filter { $0 != baseCode }
        if !wanted.isEmpty {
            query.append(URLQueryItem(name: "symbols", value: wanted.joined(separator: ",")))
        }
        components.queryItems = query
        guard let url = components.url else {
            throw AppError.validationFailed("Invalid exchange-rate URL")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            throw AppError.validationFailed("Couldn't reach the exchange-rate service")
        }

        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AppError.validationFailed("Exchange-rate service returned an error")
        }

        let decoded: LatestResponse
        do {
            decoded = try JSONDecoder().decode(LatestResponse.self, from: data)
        } catch {
            throw AppError.validationFailed("Couldn't read exchange-rate data")
        }

        let asOf = Self.parseDay(decoded.date) ?? Date()
        return decoded.rates.map { quote, value in
            ExchangeRate(
                base: baseCode,
                quote: quote.uppercased(),
                // Round-trip through the shortest decimal string so we don't
                // inherit binary-float noise (same trick as Plaid balances).
                rate: Decimal(string: String(value)) ?? Decimal(value),
                asOf: asOf
            )
        }
    }

    private static func parseDay(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: string)
    }
}

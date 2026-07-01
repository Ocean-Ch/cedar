import Foundation

/// Fetches a fresh exchange-rate snapshot from the provider, caches it locally,
/// and rebuilds the shared `CurrencyConverter`. Fire-and-forget on launch: the
/// cached snapshot keeps conversions working offline, so a failed refresh is a
/// no-op rather than an error the user must act on.
struct RefreshExchangeRatesUseCase {
    private let provider: ExchangeRateProvider
    private let repo: ExchangeRateRepositoryProtocol

    init(provider: ExchangeRateProvider, repo: ExchangeRateRepositoryProtocol) {
        self.provider = provider
        self.repo = repo
    }

    /// Refresh from the network. Fetches every currency the source supports for
    /// the pivot base (Frankfurter ignores the `symbols` filter when empty).
    func execute() async throws {
        let rates = try await provider.fetchLatest(base: CurrencyConverter.pivot, symbols: [])
        guard !rates.isEmpty else { return }
        try repo.upsert(rates)
        CurrencyConverter.rebuildShared(from: try repo.fetchAll())
    }

    /// Load the cached snapshot into the shared converter without hitting the
    /// network. Call at startup so the first render converts using whatever was
    /// last fetched.
    func loadFromCache() {
        guard let cached = try? repo.fetchAll() else { return }
        CurrencyConverter.rebuildShared(from: cached)
    }
}

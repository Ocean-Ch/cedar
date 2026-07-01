import Foundation

/// Local persistence for cached exchange rates. The refresh path upserts a
/// fresh snapshot; conversions read `fetchAll` to rebuild `CurrencyConverter`.
protocol ExchangeRateRepositoryProtocol: Sendable {
    func fetchAll() throws -> [ExchangeRate]
    func upsert(_ rates: [ExchangeRate]) throws
}

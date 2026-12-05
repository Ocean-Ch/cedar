import Foundation

/// Plaid transactions waiting for their account to be mapped.
protocol ParkedPlaidTransactionRepositoryProtocol {
    func fetchAll() throws -> [ParkedPlaidTransaction]
    func save(_ parked: ParkedPlaidTransaction) throws
    func delete(plaidTransactionId: String) throws
}

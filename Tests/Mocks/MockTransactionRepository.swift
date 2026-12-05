import Foundation
@testable import Cedar

class MockTransactionRepository: TransactionRepositoryProtocol {
    private(set) var saved: [Transaction] = []
    private(set) var deleted: [UUID] = []

    func fetchAll(filter: TransactionFilter) throws -> [Transaction] {
        var results = saved
        if let accountId = filter.accountId {
            results = results.filter { $0.accountId == accountId }
        }
        if let categoryId = filter.categoryId {
            results = results.filter { $0.categoryId == categoryId }
        }
        if let isPending = filter.isPending {
            results = results.filter { $0.isPending == isPending }
        }
        if let isRecurring = filter.isRecurring {
            results = results.filter { $0.isRecurring == isRecurring }
        }
        if let needsReview = filter.needsReview {
            results = results.filter { $0.needsReview == needsReview }
        }
        if let isUncategorized = filter.isUncategorized {
            results = results.filter { ($0.categoryId == nil) == isUncategorized }
        }
        if let searchText = filter.searchText, !searchText.isEmpty {
            results = results.filter {
                $0.merchant.range(of: searchText, options: .caseInsensitive) != nil
            }
        }
        return results
    }

    func fetch(id: UUID) throws -> Transaction? {
        saved.first { $0.id == id }
    }

    func save(_ transaction: Transaction) throws {
        if let index = saved.firstIndex(where: { $0.id == transaction.id }) {
            saved[index] = transaction
        } else {
            saved.append(transaction)
        }
    }

    func saveAll(_ transactions: [Transaction]) throws {
        for transaction in transactions {
            try save(transaction)
        }
    }

    func delete(id: UUID) throws {
        deleted.append(id)
        saved.removeAll { $0.id == id }
    }

    func deleteAll(accountId: UUID) throws {
        let removed = saved.filter { $0.accountId == accountId }
        deleted.append(contentsOf: removed.map(\.id))
        saved.removeAll { $0.accountId == accountId }
    }

    func sumSpending(categoryId: UUID, interval: DateInterval) throws -> Decimal {
        saved
            .filter { $0.categoryId == categoryId && interval.contains($0.date) && $0.amount < 0 }
            .reduce(Decimal.zero) { $0 + $1.amount }
    }

    func fetchTransfer(pairId: UUID) throws -> [Transaction] {
        saved.filter { $0.transferPairId == pairId }
    }

    func fetch(plaidTransactionId: String) throws -> Transaction? {
        saved.first { $0.plaidTransactionId == plaidTransactionId }
    }

    private(set) var tombstones: Set<UUID> = []

    func wasDeleted(id: UUID) throws -> Bool { tombstones.contains(id) }

    func forgetDeletion(id: UUID) throws { tombstones.remove(id) }
}

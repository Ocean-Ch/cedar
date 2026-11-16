import Foundation
@testable import Cedar

class MockAccountValueSnapshotRepository: AccountValueSnapshotRepositoryProtocol {
    private(set) var saved: [AccountValueSnapshot] = []

    func fetchAll() throws -> [AccountValueSnapshot] {
        saved.sorted { $0.date < $1.date }
    }

    func save(_ snapshot: AccountValueSnapshot) throws {
        if let index = saved.firstIndex(where: { $0.accountId == snapshot.accountId && $0.date == snapshot.date }) {
            saved[index] = snapshot
        } else {
            saved.append(snapshot)
        }
    }
}

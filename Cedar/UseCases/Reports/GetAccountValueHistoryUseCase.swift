import Foundation

/// Every recorded daily market value, oldest first — the history of the
/// accounts whose balance follows the market (brokerages linked through Plaid
/// Investments). Feeds `NetWorthHistoryCalculator`, which plots those accounts
/// from these values instead of rewinding their ledger.
struct GetAccountValueHistoryUseCase {

    private let valueSnapshots: AccountValueSnapshotRepositoryProtocol

    init(valueSnapshots: AccountValueSnapshotRepositoryProtocol) {
        self.valueSnapshots = valueSnapshots
    }

    func execute() throws -> [AccountValueSnapshot] {
        try valueSnapshots.fetchAll()
    }
}

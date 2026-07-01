import Foundation

/// Detaches a single Plaid account from Cedar by deleting its
/// `plaid_account_link`. Future syncs stop routing transactions to the
/// mapped Cedar account; that account and its already-imported history are
/// preserved and simply become manual (mirrors `DeletePlaidConnectionUseCase`,
/// which keeps `transaction` rows as a historical record).
///
/// This is the per-account counterpart to whole-institution Disconnect: a
/// user can stop syncing one account without nuking the entire connection
/// and re-Linking.
struct UnlinkPlaidAccountUseCase {

    struct Input {
        var linkId: UUID
    }

    private let links: PlaidAccountLinkRepositoryProtocol

    init(links: PlaidAccountLinkRepositoryProtocol) {
        self.links = links
    }

    func execute(_ input: Input) throws {
        try links.delete(id: input.linkId)
    }
}

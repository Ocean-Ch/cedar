import CryptoKit
import Foundation

/// Name-based (version 5) UUIDs: the same name always gives the same UUID.
///
/// With ledger sync, two devices can create the same row independently. Both
/// import the same bank transaction from Plaid, and both pair the same two legs
/// of a transfer. A random `UUID()` would give that row two identities, and
/// sync would keep both copies. Deriving the id from what the row *is* lets
/// both devices land on one record. See docs/sync.md, "Identity".
enum StableID {

    /// Cedar's own namespace, so these never collide with another app's v5 ids.
    private static let namespace = UUID(uuidString: "6F0E2C1A-9B7D-4C3E-8A51-2D4F6B8C0E17")!

    static func uuid(_ name: String) -> UUID {
        var bytes = [UInt8]()
        withUnsafeBytes(of: namespace.uuid) { bytes.append(contentsOf: $0) }
        bytes.append(contentsOf: Array(name.utf8))
        var hash = Array(Insecure.SHA1.hash(data: bytes)).prefix(16).map { $0 }
        hash[6] = (hash[6] & 0x0F) | 0x50  // version 5
        hash[8] = (hash[8] & 0x3F) | 0x80  // RFC 4122 variant
        return UUID(uuid: (
            hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
            hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]
        ))
    }

    /// The row id for a transaction imported from Plaid. Keyed on the id Plaid
    /// first issued it under: a posted transaction that replaced a pending one
    /// carries the pending id in `pending_transaction_id`, so a device that saw
    /// the pending row and a device that only saw the posted one agree.
    static func plaidTransaction(transactionId: String, pendingTransactionId: String?) -> UUID {
        uuid("plaid-transaction:" + (pendingTransactionId ?? transactionId))
    }

    /// The pair id for an automatically matched transfer or reversal. Order of
    /// the legs doesn't matter.
    static func transferPair(_ a: UUID, _ b: UUID) -> UUID {
        let legs = [a.uuidString, b.uuidString].sorted()
        return uuid("transfer-pair:" + legs.joined(separator: "+"))
    }

    /// The arriving leg recorded for an outflow into a brokerage account, and
    /// the pair id joining the two. One leg per outflow, so the outflow's id
    /// names both.
    static func contributionLeg(outflowId: UUID) -> UUID {
        uuid("contribution-leg:" + outflowId.uuidString)
    }

    static func contributionPair(outflowId: UUID) -> UUID {
        uuid("contribution-pair:" + outflowId.uuidString)
    }
}

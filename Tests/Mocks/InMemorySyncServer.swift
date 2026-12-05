import Foundation
@testable import Cedar

/// The sync server's rules (server/sync/src/index.ts) in memory, so tests
/// can run two devices against one server with no network: a space per sync
/// key, last writer wins per id, a feed position that only goes up, epochs
/// per ledger.
final class InMemorySyncServer: @unchecked Sendable {
    private struct Stored {
        var seq: Int64
        var modifiedAt: Int64
        var deleted: Bool
        var blob: String
    }

    /// One sync key's records, as the Worker keeps them under the token's hash.
    private struct Space {
        var epochs: [String: String] = [:]
        var records: [String: [String: Stored]] = [:]
    }

    private let lock = NSLock()
    private var seq: Int64 = 0
    private var spaces: [String: Space] = [:]

    /// A device's view of the server, authenticated with its token.
    func transport(authToken: String) -> SyncTransport {
        Transport(server: self, token: authToken)
    }

    /// Every stored blob, to check the server only ever holds ciphertext.
    var allBlobs: [String] {
        lock.withLock { spaces.values.flatMap { $0.records.values.flatMap { $0.values.map(\.blob) } } }
    }

    /// The token's space for a push or pull on `ledger` at `epoch`, with the
    /// Worker's errors: no ledger yet, or a different epoch.
    private func requireEpoch(_ token: String, ledger: String, epoch: String) throws {
        guard let current = spaces[token]?.epochs[ledger] else { throw SyncTransportError.noLedger }
        guard current == epoch else { throw SyncTransportError.epochChanged }
    }

    private struct Transport: SyncTransport {
        let server: InMemorySyncServer
        let token: String

        func claim() async throws {
            server.lock.withLock { if server.spaces[token] == nil { server.spaces[token] = Space() } }
        }

        func epoch(ledger: String) async throws -> String? {
            server.lock.withLock { server.spaces[token]?.epochs[ledger] }
        }

        func reset(ledger: String) async throws -> String {
            try server.lock.withLock {
                guard server.spaces[token] != nil else {
                    throw SyncTransportError.server(status: 409, message: "unclaimed")
                }
                let epoch = UUID().uuidString
                server.spaces[token]?.records[ledger] = [:]
                server.spaces[token]?.epochs[ledger] = epoch
                return epoch
            }
        }

        func push(ledger: String, epoch: String, records: [SyncWireRecord]) async throws -> Set<String> {
            try server.lock.withLock {
                try server.requireEpoch(token, ledger: ledger, epoch: epoch)
                var accepted = Set<String>()
                for record in records {
                    server.seq += 1
                    if let existing = server.spaces[token]?.records[ledger]?[record.id],
                       existing.modifiedAt > record.modifiedAt {
                        continue
                    }
                    server.spaces[token]?.records[ledger, default: [:]][record.id] = Stored(
                        seq: server.seq, modifiedAt: record.modifiedAt, deleted: record.deleted, blob: record.blob)
                    accepted.insert(record.id)
                }
                return accepted
            }
        }

        func pull(ledger: String, epoch: String, since: Int64, limit: Int) async throws -> SyncPullPage {
            try server.lock.withLock {
                try server.requireEpoch(token, ledger: ledger, epoch: epoch)
                let page = (server.spaces[token]?.records[ledger] ?? [:])
                    .filter { $0.value.seq > since }
                    .sorted { $0.value.seq < $1.value.seq }
                    .prefix(limit)
                    .map { SyncPullPage.Entry(id: $0.key, seq: $0.value.seq, modifiedAt: $0.value.modifiedAt,
                                              deleted: $0.value.deleted, blob: $0.value.blob) }
                return SyncPullPage(records: page, cursor: page.last?.seq ?? since, more: page.count == limit)
            }
        }
    }
}

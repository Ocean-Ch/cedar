import Foundation
@testable import Cedar

/// The sync server's rules (server/sync/src/index.ts) in memory, so tests
/// can run two devices against one server with no network: one owner, last
/// writer wins per id, a feed position that only goes up, epochs per ledger.
final class InMemorySyncServer: @unchecked Sendable {
    private struct Stored {
        var seq: Int64
        var modifiedAt: Int64
        var deleted: Bool
        var blob: String
    }

    private let lock = NSLock()
    private var owner: String?
    private var seq: Int64 = 0
    private var epochs: [String: String] = [:]
    private var records: [String: [String: Stored]] = [:]

    /// A device's view of the server, authenticated with its token.
    func transport(authToken: String) -> SyncTransport {
        Transport(server: self, token: authToken)
    }

    /// Every stored blob, to check the server only ever holds ciphertext.
    var allBlobs: [String] {
        lock.withLock { records.values.flatMap { $0.values.map(\.blob) } }
    }

    private func authorize(_ token: String, claiming: Bool = false) throws {
        try lock.withLock {
            if owner == nil, claiming { owner = token }
            guard owner == token else { throw SyncTransportError.unauthorized }
        }
    }

    private struct Transport: SyncTransport {
        let server: InMemorySyncServer
        let token: String

        func claim() async throws { try server.authorize(token, claiming: true) }

        func epoch(ledger: String) async throws -> String? {
            try server.authorize(token)
            return server.lock.withLock { server.epochs[ledger] }
        }

        func reset(ledger: String) async throws -> String {
            try server.authorize(token)
            let epoch = UUID().uuidString
            server.lock.withLock {
                server.records[ledger] = [:]
                server.epochs[ledger] = epoch
            }
            return epoch
        }

        func push(ledger: String, epoch: String, records: [SyncWireRecord]) async throws -> Set<String> {
            try server.authorize(token)
            return try server.lock.withLock {
                guard server.epochs[ledger] == epoch else { throw SyncTransportError.epochChanged }
                var accepted = Set<String>()
                for record in records {
                    server.seq += 1
                    if let existing = server.records[ledger]?[record.id], existing.modifiedAt > record.modifiedAt {
                        continue
                    }
                    server.records[ledger, default: [:]][record.id] = Stored(
                        seq: server.seq, modifiedAt: record.modifiedAt, deleted: record.deleted, blob: record.blob)
                    accepted.insert(record.id)
                }
                return accepted
            }
        }

        func pull(ledger: String, epoch: String, since: Int64, limit: Int) async throws -> SyncPullPage {
            try server.authorize(token)
            return try server.lock.withLock {
                guard server.epochs[ledger] == epoch else { throw SyncTransportError.epochChanged }
                let page = (server.records[ledger] ?? [:])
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

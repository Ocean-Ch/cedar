import Foundation

/// A record as the server stores it: an opaque id, when it last changed,
/// whether it is a deletion, and ciphertext. See `server/sync/src/index.ts`.
struct SyncWireRecord: Codable, Equatable, Sendable {
    var id: String
    /// Milliseconds since 1970. The server keeps the newest per id.
    var modifiedAt: Int64
    var deleted: Bool
    var blob: String
}

struct SyncPullPage: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        var id: String
        var seq: Int64
        var modifiedAt: Int64
        var deleted: Bool
        var blob: String
    }
    var records: [Entry]
    /// Pass back as `since` to continue after this page.
    var cursor: Int64
    var more: Bool
}

enum SyncTransportError: Error, Equatable {
    /// Another device replaced the ledger ("Start with This Device") since
    /// this one joined it.
    case epochChanged
    /// The server didn't accept this device's token.
    case unauthorized
    /// There's no ledger of this name on the server yet.
    case noLedger
    case server(status: Int, message: String)
}

/// The sync server, as the engine sees it. `HTTPSyncTransport` talks to the
/// Cloudflare Worker; tests use an in-memory stand-in with the same rules.
protocol SyncTransport: Sendable {
    /// Gives this secret its own space on the server, or confirms it has one.
    func claim() async throws
    /// The ledger's current epoch, or nil when it has never been started.
    func epoch(ledger: String) async throws -> String?
    /// Empties the ledger and starts a new epoch, which it returns.
    func reset(ledger: String) async throws -> String
    /// Stores records; returns the ids the server took (the rest were older
    /// than what it has).
    func push(ledger: String, epoch: String, records: [SyncWireRecord]) async throws -> Set<String>
    func pull(ledger: String, epoch: String, since: Int64, limit: Int) async throws -> SyncPullPage
}

struct HTTPSyncTransport: SyncTransport {
    let baseURL: URL
    let authToken: String
    var session: URLSession = .shared

    func claim() async throws {
        _ = try await send("POST", "v1/claim", body: [String: String]())
    }

    func epoch(ledger: String) async throws -> String? {
        struct State: Decodable { var epoch: String? }
        let data = try await send("GET", "v1/ledger", query: ["ledger": ledger])
        return try JSONDecoder().decode(State.self, from: data).epoch
    }

    func reset(ledger: String) async throws -> String {
        struct Reset: Decodable { var epoch: String }
        let data = try await send("POST", "v1/reset", body: ["ledger": ledger])
        return try JSONDecoder().decode(Reset.self, from: data).epoch
    }

    func push(ledger: String, epoch: String, records: [SyncWireRecord]) async throws -> Set<String> {
        struct Body: Encodable { var ledger: String; var epoch: String; var records: [SyncWireRecord] }
        struct Accepted: Decodable { var accepted: [String] }
        let data = try await send("POST", "v1/push", body: Body(ledger: ledger, epoch: epoch, records: records))
        return Set(try JSONDecoder().decode(Accepted.self, from: data).accepted)
    }

    func pull(ledger: String, epoch: String, since: Int64, limit: Int) async throws -> SyncPullPage {
        let data = try await send("GET", "v1/pull", query: [
            "ledger": ledger, "epoch": epoch, "since": String(since), "limit": String(limit),
        ])
        return try JSONDecoder().decode(SyncPullPage.self, from: data)
    }

    // MARK: - HTTP

    private func send(
        _ method: String, _ path: String, query: [String: String] = [:], body: (any Encodable)? = nil
    ) async throws -> Data {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components?.url else { throw SyncTransportError.server(status: 0, message: "Bad server address") }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        request.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct Failure: Decodable { var error: String }
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error ?? "HTTP \(status)"
            switch (status, message) {
            case (409, "epoch"): throw SyncTransportError.epochChanged
            case (401, _), (403, _): throw SyncTransportError.unauthorized
            case (404, "no such ledger"): throw SyncTransportError.noLedger
            default: throw SyncTransportError.server(status: status, message: message)
            }
        }
        return data
    }
}

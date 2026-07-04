#if DEBUG
import Foundation
import Darwin

/// DEBUG-only, loopback-only HTTP server that serializes the data behind
/// Cedar's screens to JSON, so an automated agent can verify screen state
/// without screenshots or manual data entry. Never compiled into Release.
///
/// Enabled only when `CEDAR_DEBUG_API` is present in the environment (the
/// Cedar-Sandbox scheme sets it), so a normal run never opens a port. The
/// value, if it parses as a port number, overrides `defaultPort`. Every
/// endpoint is read-only.
///
/// Concurrency: a background `Thread` runs the blocking accept loop. All
/// reads through the `DependencyContainer` hop to the main actor via
/// `DispatchQueue.main.sync` + `MainActor.assumeIsolated`, matching the rest
/// of the app's single-threaded data access. Only the resulting JSON string
/// (Sendable) crosses back to the socket thread.
final class DebugServer: @unchecked Sendable {

    static let defaultPort: UInt16 = 8722

    private let container: DependencyContainer
    private var listenFD: Int32 = -1

    init(container: DependencyContainer) {
        self.container = container
    }

    // MARK: - Lifecycle

    func startIfEnabled() {
        guard let raw = ProcessInfo.processInfo.environment["CEDAR_DEBUG_API"] else { return }
        // The flag just enables the server; `defaultPort` is used unless the
        // value is an explicit non-privileged port (>= 1024). So "1" / "true"
        // mean "on, default port", while "9000" overrides the port.
        let port = UInt16(raw).flatMap { $0 >= 1024 ? $0 : nil } ?? Self.defaultPort
        start(port: port)
    }

    func start(port: UInt16) {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { NSLog("[DebugServer] socket() failed"); return }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        _ = "127.0.0.1".withCString { inet_pton(AF_INET, $0, &addr.sin_addr) } // loopback only

        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            NSLog("[DebugServer] bind() failed on port \(port) (errno \(errno))")
            close(fd); return
        }
        guard Darwin.listen(fd, 8) == 0 else {
            NSLog("[DebugServer] listen() failed"); close(fd); return
        }
        listenFD = fd

        let thread = Thread { [weak self] in self?.acceptLoop(fd) }
        thread.name = "com.oceanchen.Cedar.DebugServer"
        thread.stackSize = 1 << 20
        thread.start()

        NSLog("[DebugServer] read-only API on http://127.0.0.1:\(port)  (env=\(PlaidEnvironment.current.name), db=\(PlaidEnvironment.current.databaseFileName))")
    }

    // MARK: - Socket plumbing (background thread)

    private func acceptLoop(_ fd: Int32) {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                break
            }
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            handleClient(client)
        }
    }

    private func handleClient(_ fd: Int32) {
        defer { close(fd) }
        guard let requestLine = Self.readRequestLine(fd) else { return }
        let parts = requestLine.split(separator: " ")
        let method = parts.first.map(String.init) ?? ""
        let target = parts.count > 1 ? String(parts[1]) : "/"
        guard method == "GET" else {
            Self.write(fd, Self.httpResponse(status: 405, json: #"{"error":"only GET is supported"}"#))
            return
        }
        let (path, queryString) = Self.splitTarget(target)
        let query = Self.parseQuery(queryString)
        let (status, json) = computeResponse(path: path, query: query)
        Self.write(fd, Self.httpResponse(status: status, json: json))
    }

    /// Bridges from the socket thread to the main actor for container access.
    private func computeResponse(path: String, query: [String: String]) -> (Int, String) {
        DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                self.route(path: path, query: query)
            }
        }
    }

    // MARK: - Routing (main actor)

    @MainActor
    private func route(path: String, query: [String: String]) -> (Int, String) {
        do {
            switch path {
            case "/", "/health":
                return (200, try Self.encodeJSON(healthDTO()))
            case "/screens/accounts":
                return (200, try Self.encodeJSON(accountsDTO()))
            case "/screens/account-flows":
                return (200, try Self.encodeJSON(accountFlowsDTO(query: query)))
            case "/screens/transactions":
                return (200, try Self.encodeJSON(transactionsDTO(query: query)))
            case "/screens/plaid":
                return (200, try Self.encodeJSON(plaidDTO()))
            case "/reports/networth":
                return (200, try Self.encodeJSON(netWorthDTO()))
            case "/reports/networth-history":
                return (200, try Self.encodeJSON(netWorthHistoryDTO()))
            case "/reports/spending":
                return (200, try Self.encodeJSON(spendingDTO(query: query)))
            case "/db/tables":
                return (200, try Self.encodeJSON(["tables": container.debugQueryService.tables()]))
            case "/db/query":
                guard let sql = query["sql"], !sql.isEmpty else {
                    return (400, Self.errorJSON("missing ?sql= parameter"))
                }
                let result = try container.debugQueryService.query(sql)
                return (200, try Self.encodeJSON(DBQueryDTO(
                    columns: result.columns, rowCount: result.rows.count, rows: result.rows)))
            default:
                return (404, try Self.encodeJSON(NotFoundDTO(error: "not found", routes: Self.routeList)))
            }
        } catch let e as DebugQueryService.DebugQueryError {
            return (400, Self.errorJSON(e.errorDescription ?? "bad request"))
        } catch {
            return (500, Self.errorJSON((error as NSError).localizedDescription))
        }
    }

    private static let routeList = [
        "/health",
        "/screens/accounts",
        "/screens/account-flows?range=1M|3M|1Y|5Y|all",
        "/screens/transactions?review=true&accountId=<uuid>&pending=true&transfers=true&limit=200",
        "/screens/plaid",
        "/reports/networth",
        "/reports/networth-history",
        "/reports/spending?from=YYYY-MM-DD&to=YYYY-MM-DD&kind=expense|income",
        "/db/tables",
        "/db/query?sql=SELECT%20...",
    ]

    // MARK: - Screen builders (main actor)

    @MainActor
    private func healthDTO() -> HealthDTO {
        HealthDTO(
            ok: true,
            environment: PlaidEnvironment.current.name,
            databaseFile: PlaidEnvironment.current.databaseFileName,
            time: Date(),
            routes: Self.routeList
        )
    }

    @MainActor
    private func accountsDTO() throws -> AccountsResponseDTO {
        let accounts = try container.getAccounts.execute()
        let balances = try container.getAccountBalance.executeAll()
        let dtos = accounts.map { a in
            AccountDTO(
                id: a.id.uuidString, name: a.name, type: a.type.rawValue, currency: a.currency,
                openingBalance: Self.money(a.openingBalance),
                liveBalance: Self.money(balances[a.id] ?? a.openingBalance))
        }
        return AccountsResponseDTO(count: dtos.count, accounts: dtos)
    }

    /// Per-account windowed cash-flow decomposition — the numbers behind each
    /// account card's IN / OUT, plus the two components a card hides
    /// (`startBalance` and `transfersNet`) that explain why IN − OUT rarely
    /// equals the balance. Transfers are always broken out here (not folded
    /// into inflow/outflow) so the identity is inspectable:
    /// `liveBalance == startBalance + inflow − outflow + transfersNet`.
    @MainActor
    private func accountFlowsDTO(query: [String: String]) throws -> AccountFlowsResponseDTO {
        let accounts = try container.getAccounts.execute()
        let balances = try container.getAccountBalance.executeAll()
        let allTx = try container.getTransactions.execute(filter: TransactionFilter())
        let byAccount = Dictionary(grouping: allTx, by: { $0.accountId })

        let now = Date()
        let range = Self.chartRange(query["range"])
        let windowStart = range.lowerBoundDate(from: now)
            ?? allTx.map(\.date).min() ?? now

        let dtos = accounts.map { a -> AccountFlowsDTO in
            let live = balances[a.id] ?? a.openingBalance
            let flows = AccountFlowsCalculator.flows(
                liveBalance: live,
                transactions: byAccount[a.id] ?? [],
                windowStart: windowStart,
                referenceDate: now,
                includeTransfersInFlows: false
            )
            return AccountFlowsDTO(
                name: a.name,
                currency: a.currency,
                liveBalance: Self.money(live),
                startBalance: Self.money(flows.startBalance),
                inflow: Self.money(flows.inflow),
                outflow: Self.money(flows.outflow),
                transfersNet: Self.money(flows.transfersNet),
                netChange: Self.money(flows.netChange))
        }
        return AccountFlowsResponseDTO(
            range: range.contextLabel,
            windowStart: windowStart,
            referenceDate: now,
            identity: "liveBalance == startBalance + inflow - outflow + transfersNet (posted-only, each account's own currency)",
            accounts: dtos)
    }

    /// Maps a friendly `?range=` value (1M/3M/1Y/5Y/all) to a `ChartRange`,
    /// defaulting to the Accounts screen's own default of one month.
    private static func chartRange(_ raw: String?) -> ChartRange {
        switch raw?.lowercased() {
        case "3m": return .threeMonths
        case "1y": return .oneYear
        case "5y": return .fiveYears
        case "all", "alltime", "all-time": return .allTime
        default: return .oneMonth
        }
    }

    @MainActor
    private func transactionsDTO(query: [String: String]) throws -> TransactionsResponseDTO {
        var filter = TransactionFilter()
        if Self.isTrue(query["review"]) { filter.needsReview = true }
        if Self.isTrue(query["pending"]) { filter.isPending = true }
        if let acc = query["accountId"], let uuid = UUID(uuidString: acc) { filter.accountId = uuid }
        let limit = Int(query["limit"] ?? "") ?? 200

        var matched = try container.getTransactions.execute(filter: filter)
        if Self.isTrue(query["transfers"]) { matched = matched.filter { $0.transferPairId != nil } }
        let accountsById = Dictionary(uniqueKeysWithValues:
            try container.getAccounts.execute().map { ($0.id, $0.name) })
        let categoriesById = Dictionary(uniqueKeysWithValues:
            try container.categoryRepo.fetchAll().map { ($0.id, $0.name) })

        let dtos = matched.prefix(max(0, limit)).map { t in
            TransactionDTO(
                id: t.id.uuidString, date: t.date, merchant: t.merchant, amount: Self.money(t.amount),
                accountId: t.accountId.uuidString, accountName: accountsById[t.accountId],
                categoryId: t.categoryId?.uuidString,
                categoryName: t.categoryId.flatMap { categoriesById[$0] },
                isPending: t.isPending, needsReview: t.needsReview,
                importSource: t.importSource, plaidTransactionId: t.plaidTransactionId, note: t.note,
                transferPairId: t.transferPairId?.uuidString, plaidCategory: t.plaidCategory)
        }
        var echo: [String: String] = [:]
        for key in ["review", "pending", "accountId", "limit", "transfers"] where query[key] != nil { echo[key] = query[key] }
        return TransactionsResponseDTO(
            matched: matched.count, returned: dtos.count, filter: echo, transactions: Array(dtos))
    }

    @MainActor
    private func plaidDTO() throws -> PlaidResponseDTO {
        let connections = try container.getPlaidConnections.execute()
        let accountsById = Dictionary(uniqueKeysWithValues:
            try container.getAccounts.execute().map { ($0.id, $0.name) })
        let dtos = try connections.map { c -> PlaidConnectionDTO in
            let links = try container.plaidAccountLinkRepo.fetch(connectionId: c.id)
            let linkDTOs = links.map { l in
                PlaidAccountLinkDTO(
                    plaidAccountId: l.plaidAccountId, plaidAccountName: l.plaidAccountName,
                    plaidAccountType: l.plaidAccountType, plaidAccountSubtype: l.plaidAccountSubtype,
                    cedarAccountId: l.cedarAccountId.uuidString, cedarAccountName: accountsById[l.cedarAccountId])
            }
            return PlaidConnectionDTO(
                id: c.id.uuidString, institutionName: c.institutionName, institutionId: c.institutionId,
                syncStatus: c.syncStatus.rawValue, lastSyncedAt: c.lastSyncedAt,
                lastErrorMessage: c.lastErrorMessage, hasCursor: c.cursor?.isEmpty == false,
                accountLinks: linkDTOs)
        }
        return PlaidResponseDTO(count: dtos.count, connections: dtos)
    }

    @MainActor
    private func netWorthDTO() throws -> NetWorthResponseDTO {
        let o = try container.getNetWorth.execute()
        let breakdown = o.breakdown.map { item -> NetWorthLineDTO in
            let type: String
            switch item.type {
            case .account: type = "account"
            case .asset: type = "asset"
            case .liability: type = "liability"
            }
            return NetWorthLineDTO(name: item.name, type: type, value: Self.money(item.value))
        }
        return NetWorthResponseDTO(
            netWorth: Self.money(o.netWorth), accountsTotal: Self.money(o.accountsTotal),
            assetsTotal: Self.money(o.assetsTotal), liabilitiesTotal: Self.money(o.liabilitiesTotal),
            breakdown: breakdown)
    }

    /// Daily net-worth series — the exact points the dashboard chart plots and
    /// hovers. Shares `NetWorthHistoryCalculator` with the dashboard, so this is
    /// a faithful readout of the curve (each point = one hoverable day). The
    /// final point equals `/reports/networth`'s `netWorth` (the series snaps to
    /// the canonical total).
    @MainActor
    private func netWorthHistoryDTO() throws -> NetWorthHistoryResponseDTO {
        let nw = try container.getNetWorth.execute()
        let accounts = try container.getAccounts.execute()
        let transactions = try container.getTransactions.execute(filter: TransactionFilter())
        let points = NetWorthHistoryCalculator.build(
            accounts: accounts,
            transactions: transactions,
            netWorth: nw.netWorth,
            nonAccountNetWorth: nw.assetsTotal - nw.liabilitiesTotal
        )
        return NetWorthHistoryResponseDTO(
            currency: AppPreferences.displayCurrencyCode,
            count: points.count,
            from: points.first?.date,
            to: points.last?.date,
            netWorth: Self.money(nw.netWorth),
            points: points.map { NetWorthHistoryPointDTO(date: $0.date, amount: Self.money($0.amount)) })
    }

    @MainActor
    private func spendingDTO(query: [String: String]) throws -> SpendingResponseDTO {
        let calendar = Calendar.current
        let now = Date()
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let from = query["from"].flatMap(Self.parseDate) ?? monthStart
        let to = query["to"].flatMap(Self.parseDate) ?? now
        let interval = DateInterval(start: min(from, to), end: max(from, to))
        let kind: CategoryKind = (query["kind"] == "income") ? .income : .expense

        let rows = try container.getSpendingByCategory.execute(
            .init(interval: interval, includeSubcategories: true, kind: kind))
        let total = rows.reduce(Decimal.zero) { $0 + $1.amount }
        let rowDTOs = rows.map { r in
            SpendingRowDTO(
                categoryId: r.category.id.uuidString, categoryName: r.category.name,
                amount: Self.money(r.amount), percentOfTotal: Self.money(r.percentOfTotal))
        }
        return SpendingResponseDTO(
            from: interval.start, to: interval.end, kind: kind.rawValue,
            total: Self.money(total), rows: rowDTOs)
    }

    // MARK: - Encoding helpers

    private static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private static func errorJSON(_ message: String) -> String {
        (try? encodeJSON(["error": message])) ?? #"{"error":"internal error"}"#
    }

    /// Money is serialized as an exact decimal *string* so an agent never has
    /// to reason about float rounding or sign ambiguity.
    private static func money(_ d: Decimal) -> String { "\(d)" }

    /// Double overload for chart-geometry values (net-worth history points),
    /// rounded to cents so float noise never leaks into the JSON. C-locale
    /// `%f` (no locale arg) always emits a `.` separator — safe for JSON.
    private static func money(_ d: Double) -> String { String(format: "%.2f", d) }

    private static func isTrue(_ s: String?) -> Bool { s == "true" || s == "1" }

    private static func parseDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    // MARK: - Minimal HTTP

    private static func readRequestLine(_ fd: Int32) -> String? {
        var bytes = [UInt8]()
        var byte: UInt8 = 0
        while bytes.count < 8192 {
            let n = recv(fd, &byte, 1, 0)
            if n <= 0 { break }
            if byte == 0x0A { // \n terminates the request line
                if bytes.last == 0x0D { bytes.removeLast() }
                return String(decoding: bytes, as: UTF8.self)
            }
            bytes.append(byte)
        }
        return bytes.isEmpty ? nil : String(decoding: bytes, as: UTF8.self)
    }

    private static func write(_ fd: Int32, _ bytes: [UInt8]) {
        bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < raw.count {
                let n = send(fd, base + sent, raw.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }

    private static func httpResponse(status: Int, json: String) -> [UInt8] {
        let body = Array(json.utf8)
        var header = "HTTP/1.1 \(status) \(statusText(status))\r\n"
        header += "Content-Type: application/json; charset=utf-8\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Connection: close\r\n\r\n"
        return Array(header.utf8) + body
    }

    private static func statusText(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 400: return "Bad Request"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        default:  return "Internal Server Error"
        }
    }

    private static func splitTarget(_ target: String) -> (path: String, query: String) {
        guard let idx = target.firstIndex(of: "?") else { return (target, "") }
        return (String(target[..<idx]), String(target[target.index(after: idx)...]))
    }

    private static func parseQuery(_ queryString: String) -> [String: String] {
        guard !queryString.isEmpty else { return [:] }
        var result: [String: String] = [:]
        for pair in queryString.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            guard let key = kv.first.map(String.init)?.removingPercentEncoding, !key.isEmpty else { continue }
            let value = kv.count > 1 ? (String(kv[1]).removingPercentEncoding ?? "") : ""
            result[key] = value
        }
        return result
    }
}

// MARK: - Response DTOs

private struct HealthDTO: Encodable {
    let ok: Bool
    let environment: String
    let databaseFile: String
    let time: Date
    let routes: [String]
}

private struct AccountDTO: Encodable {
    let id: String
    let name: String
    let type: String
    let currency: String
    let openingBalance: String
    let liveBalance: String
}

private struct AccountsResponseDTO: Encodable {
    let count: Int
    let accounts: [AccountDTO]
}

private struct AccountFlowsDTO: Encodable {
    let name: String
    let currency: String
    let liveBalance: String
    let startBalance: String
    let inflow: String
    let outflow: String
    let transfersNet: String
    let netChange: String
}

private struct AccountFlowsResponseDTO: Encodable {
    let range: String
    let windowStart: Date
    let referenceDate: Date
    let identity: String
    let accounts: [AccountFlowsDTO]
}

private struct TransactionDTO: Encodable {
    let id: String
    let date: Date
    let merchant: String
    let amount: String
    let accountId: String
    let accountName: String?
    let categoryId: String?
    let categoryName: String?
    let isPending: Bool
    let needsReview: Bool
    let importSource: String?
    let plaidTransactionId: String?
    let note: String?
    let transferPairId: String?
    let plaidCategory: String?
}

private struct TransactionsResponseDTO: Encodable {
    let matched: Int
    let returned: Int
    let filter: [String: String]
    let transactions: [TransactionDTO]
}

private struct PlaidAccountLinkDTO: Encodable {
    let plaidAccountId: String
    let plaidAccountName: String
    let plaidAccountType: String
    let plaidAccountSubtype: String
    let cedarAccountId: String
    let cedarAccountName: String?
}

private struct PlaidConnectionDTO: Encodable {
    let id: String
    let institutionName: String
    let institutionId: String
    let syncStatus: String
    let lastSyncedAt: Date?
    let lastErrorMessage: String?
    let hasCursor: Bool
    let accountLinks: [PlaidAccountLinkDTO]
}

private struct PlaidResponseDTO: Encodable {
    let count: Int
    let connections: [PlaidConnectionDTO]
}

private struct NetWorthLineDTO: Encodable {
    let name: String
    let type: String
    let value: String
}

private struct NetWorthResponseDTO: Encodable {
    let netWorth: String
    let accountsTotal: String
    let assetsTotal: String
    let liabilitiesTotal: String
    let breakdown: [NetWorthLineDTO]
}

private struct NetWorthHistoryPointDTO: Encodable {
    let date: Date
    let amount: String
}

private struct NetWorthHistoryResponseDTO: Encodable {
    let currency: String
    let count: Int
    let from: Date?
    let to: Date?
    let netWorth: String
    let points: [NetWorthHistoryPointDTO]
}

private struct SpendingRowDTO: Encodable {
    let categoryId: String
    let categoryName: String
    let amount: String
    let percentOfTotal: String
}

private struct SpendingResponseDTO: Encodable {
    let from: Date
    let to: Date
    let kind: String
    let total: String
    let rows: [SpendingRowDTO]
}

private struct DBQueryDTO: Encodable {
    let columns: [String]
    let rowCount: Int
    let rows: [[String?]]
}

private struct NotFoundDTO: Encodable {
    let error: String
    let routes: [String]
}
#endif

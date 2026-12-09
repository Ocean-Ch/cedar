#if DEBUG
import Foundation
import Darwin

/// DEBUG-only, loopback-only HTTP server that serializes the data behind
/// Cedar's screens to JSON, so an automated agent can verify screen state
/// without screenshots or manual data entry — and, via `POST /actions/*`,
/// drive the same use cases the UI does (sync, reconcile, transfer pairing,
/// categorization). Never compiled into Release.
///
/// Enabled only when `CEDAR_DEBUG_API` is present in the environment (the
/// Cedar-Sandbox scheme sets it), so a normal run never opens a port. The
/// value, if it parses as a port number, overrides `defaultPort`. All `GET`
/// endpoints are read-only; every mutation goes through an existing use case
/// or the sync engine, so an agent can never bypass domain invariants.
///
/// Concurrency: a background `Thread` runs the blocking accept loop and
/// hands each connection to its own short-lived thread (with recv/send
/// timeouts), so a slow or idle client never blocks other requests. All
/// reads through the `DependencyContainer` hop to the main actor via
/// `DispatchQueue.main.sync` + `MainActor.assumeIsolated`, matching the rest
/// of the app's single-threaded data access — so handlers still serialize
/// there. Async actions (sync/reconcile await Plaid) run as a main-actor
/// `Task` while the socket thread parks on a semaphore. Only the resulting
/// JSON string (Sendable) crosses back. `/health` alone skips the main-actor
/// hop, so it answers (and reports `mainActorResponsive`) even mid-action.
final class DebugServer: @unchecked Sendable {

    static let defaultPort: UInt16 = 8722

    /// The Cedar executable's modification time — bumps on every rebuild, so
    /// /health can prove *which build* an instance is running. The route list
    /// alone can't: it only changes when routes are added/removed, not when
    /// dispatch internals change, so an old build serving new-looking routes is
    /// indistinguishable without this. Compare against a known commit/build
    /// time to tell whether a fix is actually deployed to a given instance.
    private static let builtAt: Date? = {
        guard let path = Bundle.main.executablePath,
              let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        return attrs[.modificationDate] as? Date
    }()

    private let container: DependencyContainer
    private var listenFD: Int32 = -1
    /// When this server (process) came up — exposed via /health so a client
    /// can tell a fresh relaunch from a stale instance still holding the port.
    private let launchedAt = Date()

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
            // EADDRINUSE almost always means an older Cedar instance is still
            // running and serving the port — this build came up fine, but every
            // API client is talking to the OLD one. Compare /health's
            // launchedAt/pid to detect that from outside.
            NSLog("""
                [DebugServer] bind() failed on port \(port) (errno \(errno)\
                \(errno == EADDRINUSE ? ", address in use" : "")). \
                A previous Cedar instance is likely still serving this port — \
                quit it (check /health launchedAt/pid) and relaunch, or API \
                calls will keep hitting the stale build.
                """)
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

    /// Each connection gets its own short-lived thread, so one slow request
    /// (a long action, a heavy /db/query) or an idle socket (a browser
    /// preconnect, a half-open connection left by an aborted client) can
    /// never wedge the accept loop and starve every request behind it.
    /// Handlers still serialize on the main actor for container access, so
    /// concurrency here adds throughput only in the socket plumbing.
    private func acceptLoop(_ fd: Int32) {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                break
            }
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            // A peer that stops sending mid-request gets dropped instead of
            // pinning its handler thread forever. Does not affect long
            // actions — those park on a semaphore, not on recv().
            var timeout = timeval(tv_sec: 10, tv_usec: 0)
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            let thread = Thread { [weak self] in self?.handleClient(client) }
            thread.name = "com.oceanchen.Cedar.DebugServer.client"
            thread.stackSize = 1 << 20
            thread.start()
        }
    }

    private func handleClient(_ fd: Int32) {
        defer { close(fd) }
        guard let request = Self.readRequest(fd) else { return }
        let (path, queryString) = Self.splitTarget(request.target)
        let query = Self.parseQuery(queryString)
        let (status, json) = computeResponse(
            method: request.method, path: path, query: query, body: request.body)
        Self.write(fd, Self.httpResponse(status: status, json: json))
    }

    /// Bridges from the socket thread to the main actor for container access.
    /// `GET` reads run synchronously under `DispatchQueue.main.sync`; `POST`
    /// actions may await Plaid, so they run as a main-actor `Task` while this
    /// socket thread parks on a semaphore (generous timeout — a first sync
    /// pages through months of history).
    private func computeResponse(
        method: String, path: String, query: [String: String], body: Data
    ) -> (Int, String) {
        if path.hasPrefix("/actions/") {
            guard method == "POST" else {
                return (405, Self.errorJSON("actions require POST"))
            }
            // Only sync/reconcile await Plaid; they need the async hop and a
            // long budget. Every other mutation is synchronous, so run it on
            // the main actor the exact way GET reads do — a `DispatchQueue.main`
            // .sync block — instead of a `Task { @MainActor }`. An async
            // main-actor Task can be scheduled differently from a main.sync
            // block when the app's own main-actor work is heavy (live SwiftUI +
            // ValueObservation recompute on every change), which showed up as a
            // synchronous mutation hanging for the full client timeout while
            // reads on either side of it returned instantly. Same hop as reads
            // = no worse than a read under load.
            if Self.plaidActionPaths.contains(path) {
                return awaitPlaidAction(path: path, body: body)
            }
            return DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    self.routeSyncAction(path: path, body: body)
                }
            }
        }
        guard method == "GET" else {
            return (405, Self.errorJSON("only GET (reads) and POST /actions/* are supported"))
        }
        // Health never touches the container, so it answers even while a
        // long action or query occupies the main actor — and reports that.
        if path == "/" || path == "/health" {
            return healthResponse()
        }
        return DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                self.route(path: path, query: query)
            }
        }
    }

    /// Liveness probe served off the main actor. `mainActorResponsive` is
    /// whether the main queue answered a ping within a second — false means
    /// the app is busy (long sync, heavy query) and other endpoints will
    /// queue behind it.
    private func healthResponse() -> (Int, String) {
        let ping = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { ping.signal() }
        let responsive = ping.wait(timeout: .now() + 1) == .success
        let dto = HealthDTO(
            ok: true,
            environment: PlaidEnvironment.current.name,
            databaseFile: PlaidEnvironment.current.databaseFileName,
            mainActorResponsive: responsive,
            pid: ProcessInfo.processInfo.processIdentifier,
            launchedAt: launchedAt,
            builtAt: Self.builtAt,
            time: Date(),
            routes: Self.routeList)
        return (200, (try? Self.encodeJSON(dto)) ?? Self.errorJSON("internal error"))
    }

    /// Carries an async action's response from the main-actor task back to
    /// the parked socket thread. The semaphore orders the write before the
    /// read, so the unchecked access is race-free.
    private final class ResultBox: @unchecked Sendable {
        var value: (Int, String)?
        let semaphore = DispatchSemaphore(value: 0)
    }

    // MARK: - Routing (main actor)

    @MainActor
    private func route(path: String, query: [String: String]) -> (Int, String) {
        do {
            switch path {
            case "/screens/accounts":
                return (200, try Self.encodeJSON(accountsDTO()))
            case "/screens/account-flows":
                return (200, try Self.encodeJSON(accountFlowsDTO(query: query)))
            case "/screens/transactions":
                return (200, try Self.encodeJSON(transactionsDTO(query: query)))
            case "/screens/categories":
                return (200, try Self.encodeJSON(categoriesDTO()))
            case "/screens/tags":
                return (200, try Self.encodeJSON(tagsDTO()))
            case "/screens/budgets":
                return (200, try Self.encodeJSON(budgetsDTO(query: query)))
            case "/screens/rules":
                return (200, try Self.encodeJSON(rulesDTO()))
            case "/screens/plaid":
                return (200, try Self.encodeJSON(plaidDTO()))
            case "/suggest/transfer-pairs":
                return (200, try Self.encodeJSON(transferSuggestionsDTO()))
            case "/reports/networth":
                return (200, try Self.encodeJSON(netWorthDTO()))
            case "/reports/networth-history":
                return (200, try Self.encodeJSON(netWorthHistoryDTO()))
            case "/reports/spending":
                return (200, try Self.encodeJSON(spendingDTO(query: query)))
            case "/cloud-sync":
                return (200, try Self.encodeJSON(cloudSyncStatus()))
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
        } catch let appError as AppError {
            return (400, Self.errorJSON((appError as NSError).localizedDescription))
        } catch {
            return (500, Self.errorJSON((error as NSError).localizedDescription))
        }
    }

    private static let routeList = [
        "/health",
        "/screens/accounts",
        "/screens/account-flows?range=1M|3M|1Y|5Y|all",
        "/screens/transactions?review=true&accountId=<uuid>&pending=true&transfers=true&uncategorized=true&from=YYYY-MM-DD&to=YYYY-MM-DD&q=<merchant>&tagId=<uuid>|tagName=<name>&limit=200",
        "/screens/categories",
        "/screens/tags",
        "/screens/budgets?asOf=YYYY-MM-DD",
        "/screens/rules",
        "/screens/plaid",
        "/suggest/transfer-pairs",
        "/reports/networth",
        "/reports/networth-history",
        "/reports/spending?from=YYYY-MM-DD&to=YYYY-MM-DD&kind=expense|income",
        "/cloud-sync — ledger sync status and outbox size",
        "/db/tables",
        "/db/query?sql=SELECT%20...",
        "POST /actions/sync {connectionId?}",
        "POST /actions/reconcile-balances {connectionId?}",
        "POST /actions/mark-transfer {firstId, secondId} — different accounts, or an exact reversal within one account",
        "POST /actions/unmark-transfer {id}",
        "POST /actions/mark-transfer-to-account {transactionId, toAccountId} — an outflow into a market-valued (brokerage) account, which records the arriving leg itself",
        "POST /actions/set-category {transactionId, categoryId | categoryName | clear:true}",
        "POST /actions/mark-seen {ids: [uuid]}",
        "POST /actions/create-rule {merchantContains, categoryId | categoryName | tagId | tagName | transferToAccountId, name?}",
        "POST /actions/update-rule {ruleId, name?, merchantContains?, categoryId? | categoryName? | tagId? | tagName?, active?}",
        "POST /actions/delete-rule {ruleId}",
        "POST /actions/run-categorization {scope?: backlog|reapply}",
        "POST /actions/create-category {name, kind?: expense|income, color?, icon?, parentCategoryId? | parentCategoryName?}",
        "POST /actions/update-category {categoryId | categoryName, name?, kind?, color?, icon?}",
        "POST /actions/delete-category {categoryId | categoryName, reassignToId? | reassignToName?}",
        "POST /actions/create-tag {name}",
        "POST /actions/update-tag {tagId | tagName, name}",
        "POST /actions/delete-tag {tagId | tagName}",
        "POST /actions/set-tags {transactionIds: [uuid], tagIds? | tagNames?, mode?: replace|add|remove}",
        "POST /actions/create-budget {categoryId | categoryName, amount, period?: weekly|monthly|custom, startDate?, endDate?, rollover?, alertThreshold?: 0-1}",
        "POST /actions/update-budget {budgetId | categoryId | categoryName, amount?, period?, rollover?, alertThreshold?}",
        "POST /actions/delete-budget {budgetId | categoryId | categoryName}",
        "POST /actions/create-account {name, type: chequing|savings|credit|investment|cash, currency, openingBalance?}",
        "POST /actions/update-account {accountId, name?, type?, currency?}",
        "POST /actions/delete-account {accountId, confirm?: true} — omit confirm for a dry-run preview; Plaid-linked accounts are refused",
        "POST /actions/create-transaction {accountId, date: YYYY-MM-DD, amount, merchant, note?, categoryId? | categoryName?, tagIds? | tagNames?, currency?: ISO code the amount is denominated in — converted into the account's currency, original preserved}",
        "POST /actions/update-transaction {transactionId, amount?, currency?, date?, merchant?, note?}",
        "POST /actions/delete-transaction {transactionId}",
        "POST /actions/cloud-sync {mode: this-device|adopt|now|off, server?} — the Settings → Sync buttons; returns at once, poll /cloud-sync",
    ]

    // MARK: - Actions (main actor)

    /// The only actions that `await` (Plaid network). They alone take the
    /// async main-actor Task + semaphore hop in `computeResponse`; every other
    /// mutation is synchronous and takes the same `main.sync` hop as reads.
    private static let plaidActionPaths: Set<String> = [
        "/actions/sync", "/actions/reconcile-balances",
    ]

    /// Runs a Plaid-backed action as a main-actor `Task` while the socket
    /// thread parks on a semaphore (generous 300s budget — a first sync pages
    /// through months of history). Reserved for the two paths that actually
    /// await; synchronous mutations never come here (see `computeResponse`).
    private func awaitPlaidAction(path: String, body: Data) -> (Int, String) {
        let box = ResultBox()
        Task { @MainActor [weak self] in
            box.value = await self?.routeAction(path: path, body: body)
                ?? (500, Self.errorJSON("server is gone"))
            box.semaphore.signal()
        }
        guard box.semaphore.wait(timeout: .now() + 300) == .success else {
            NSLog("[DebugServer] %@ exceeded 300s — its task is still running on the main actor and will delay requests until it finishes", path)
            return (504, Self.errorJSON(
                "action timed out after 300s (it may still be running — check /health for mainActorResponsive before retrying)"))
        }
        return box.value ?? (500, Self.errorJSON("internal error"))
    }

    /// Dispatches the two Plaid-backed actions (sync/reconcile) that await the
    /// network. Every mutation goes through the same use case or engine entry
    /// point the UI uses — the debug surface adds no second write path.
    @MainActor
    private func routeAction(path: String, body: Data) async -> (Int, String) {
        let params = Self.jsonBody(body)
        do {
            switch path {
            case "/actions/sync":
                return (200, try Self.encodeJSON(await syncAction(params)))
            case "/actions/reconcile-balances":
                return (200, try Self.encodeJSON(await reconcileAction(params)))
            default:
                return (404, try Self.encodeJSON(NotFoundDTO(error: "unknown action", routes: Self.routeList)))
            }
        } catch let appError as AppError {
            return (400, Self.errorJSON((appError as NSError).localizedDescription))
        } catch {
            return (500, Self.errorJSON((error as NSError).localizedDescription))
        }
    }

    /// Dispatches every synchronous `POST /actions/*` (all mutations except
    /// Plaid sync/reconcile). Runs on the main actor via the same `main.sync`
    /// hop as GET reads, so a mutation is scheduled — and is no less reliable —
    /// than a read under main-actor load. Same invariant: goes through the
    /// UI's own use cases, no second write path to the ledger.
    @MainActor
    private func routeSyncAction(path: String, body: Data) -> (Int, String) {
        let params = Self.jsonBody(body)
        do {
            switch path {
            case "/actions/mark-transfer":
                guard let first = Self.uuid(params, "firstId"),
                      let second = Self.uuid(params, "secondId") else {
                    return (400, Self.errorJSON("firstId and secondId (uuids) are required"))
                }
                try container.markTransfer.execute(.init(firstId: first, secondId: second))
                let pairId = try container.transactionRepo.fetch(id: first)?.transferPairId
                return (200, try Self.encodeJSON([
                    "ok": "true", "transferPairId": pairId?.uuidString ?? ""]))
            case "/actions/mark-transfer-to-account":
                guard let transactionId = Self.uuid(params, "transactionId"),
                      let accountId = Self.uuid(params, "toAccountId") else {
                    return (400, Self.errorJSON("transactionId and toAccountId (uuids) are required"))
                }
                let leg = try container.markTransferToAccount.execute(
                    .init(transactionId: transactionId, toAccountId: accountId))
                return (200, try Self.encodeJSON([
                    "ok": "true", "transferPairId": leg.transferPairId?.uuidString ?? "",
                    "contributionId": leg.id.uuidString]))
            case "/actions/unmark-transfer":
                guard let id = Self.uuid(params, "id") else {
                    return (400, Self.errorJSON("id (uuid) is required"))
                }
                try container.unmarkTransfer.execute(.init(id: id))
                return (200, try Self.encodeJSON(["ok": "true"]))
            case "/actions/set-category":
                guard let transactionId = Self.uuid(params, "transactionId") else {
                    return (400, Self.errorJSON("transactionId (uuid) is required"))
                }
                if (params["clear"] as? Bool) == true {
                    guard params["categoryId"] == nil, params["categoryName"] == nil else {
                        return (400, Self.errorJSON("clear:true cannot be combined with categoryId/categoryName"))
                    }
                    _ = try container.updateTransaction.execute(
                        .init(id: transactionId, clearCategory: true))
                    return (200, try Self.encodeJSON(["ok": "true", "categoryId": ""]))
                }
                guard let categoryId = try resolveCategory(params) else {
                    return (400, Self.errorJSON("categoryId (uuid), categoryName (existing category), or clear:true is required"))
                }
                _ = try container.updateTransaction.execute(
                    .init(id: transactionId, categoryId: categoryId))
                return (200, try Self.encodeJSON(["ok": "true", "categoryId": categoryId.uuidString]))
            case "/actions/mark-seen":
                let ids = ((params["ids"] as? [Any]) ?? [])
                    .compactMap { ($0 as? String).flatMap(UUID.init(uuidString:)) }
                guard !ids.isEmpty else {
                    return (400, Self.errorJSON("ids (array of uuids) is required"))
                }
                let output = try container.markSeen.execute(.init(ids: ids))
                return (200, try Self.encodeJSON(["requested": ids.count, "marked": output.marked]))
            case "/actions/create-rule":
                return try createRuleAction(params)
            case "/actions/update-rule":
                return try updateRuleAction(params)
            case "/actions/delete-rule":
                return try deleteRuleAction(params)
            case "/actions/run-categorization":
                let scope: SuggestCategoriesUseCase.Scope =
                    (params["scope"] as? String) == "reapply" ? .reapplyToAutoCategorized : .backlog
                let output = try container.suggestCategories.execute(scope: scope)
                return (200, try Self.encodeJSON([
                    "scanned": output.scanned,
                    "categorized": output.categorized,
                    "recategorized": output.recategorized]))
            case "/actions/create-category":
                return try createCategoryAction(params)
            case "/actions/update-category":
                return try updateCategoryAction(params)
            case "/actions/delete-category":
                return try deleteCategoryAction(params)
            case "/actions/create-tag":
                return try createTagAction(params)
            case "/actions/update-tag":
                return try updateTagAction(params)
            case "/actions/delete-tag":
                return try deleteTagAction(params)
            case "/actions/set-tags":
                return try setTagsAction(params)
            case "/actions/create-budget":
                return try createBudgetAction(params)
            case "/actions/update-budget":
                return try updateBudgetAction(params)
            case "/actions/delete-budget":
                return try deleteBudgetAction(params)
            case "/actions/create-account":
                return try createAccountAction(params)
            case "/actions/update-account":
                return try updateAccountAction(params)
            case "/actions/delete-account":
                return try deleteAccountAction(params)
            case "/actions/create-transaction":
                return try createTransactionAction(params)
            case "/actions/update-transaction":
                return try updateTransactionAction(params)
            case "/actions/delete-transaction":
                return try deleteTransactionAction(params)
            case "/actions/cloud-sync":
                return try cloudSyncAction(params)
            default:
                return (404, try Self.encodeJSON(NotFoundDTO(error: "unknown action", routes: Self.routeList)))
            }
        } catch let appError as AppError {
            return (400, Self.errorJSON((appError as NSError).localizedDescription))
        } catch {
            return (500, Self.errorJSON((error as NSError).localizedDescription))
        }
    }

    /// Resolves a category from an id param or, failing that, a
    /// case-insensitive name param — agents usually think in names.
    /// Returns nil only when *neither* param was provided; a name that was
    /// provided but matches nothing throws a message that says so (a bare
    /// "categoryId or categoryName is required" reads as a caller bug when
    /// the real problem is a stale or misspelled name).
    @MainActor
    private func resolveCategory(
        _ params: [String: Any], idKey: String = "categoryId", nameKey: String = "categoryName"
    ) throws -> UUID? {
        if let id = Self.uuid(params, idKey) { return id }
        guard let name = (params[nameKey] as? String)?
            .trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        guard let match = try container.categoryRepo.fetchAll()
            .first(where: { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }) else {
            throw AppError.validationFailed(
                "no category named \"\(name)\" — list current names via /screens/categories")
        }
        return match.id
    }

    /// Resolves a tag the same id-or-name way `resolveCategory` resolves a
    /// category. Returns nil only when *neither* param was provided; a name
    /// that matched nothing throws a message that says so.
    @MainActor
    private func resolveTag(
        _ params: [String: Any], idKey: String = "tagId", nameKey: String = "tagName"
    ) throws -> UUID? {
        if let id = Self.uuid(params, idKey) { return id }
        guard let name = (params[nameKey] as? String)?
            .trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        guard let match = try container.tagRepo.fetchAll()
            .first(where: { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }) else {
            throw AppError.validationFailed(
                "no tag named \"\(name)\" — list current names via /screens/tags")
        }
        return match.id
    }

    /// Resolves a *list* of tags from `tagIds` (uuids) and/or `tagNames`
    /// (case-insensitive), de-duplicated in the order the caller listed them.
    /// Returns nil when neither key is present, which is how a caller says
    /// "no tags mentioned" — distinct from `tagIds: []`, an explicit "none".
    @MainActor
    private func resolveTags(_ params: [String: Any]) throws -> [UUID]? {
        guard params["tagIds"] != nil || params["tagNames"] != nil else { return nil }
        let all = try container.tagRepo.fetchAll()
        var resolved: [UUID] = []
        for raw in (params["tagIds"] as? [Any]) ?? [] {
            guard let id = (raw as? String).flatMap(UUID.init(uuidString:)) else {
                throw AppError.validationFailed("tagIds must be an array of uuid strings")
            }
            guard all.contains(where: { $0.id == id }) else {
                throw AppError.validationFailed(
                    "no tag with id \(id.uuidString) — list current tags via /screens/tags")
            }
            resolved.append(id)
        }
        for raw in (params["tagNames"] as? [Any]) ?? [] {
            guard let name = (raw as? String)?
                .trimmingCharacters(in: .whitespaces), !name.isEmpty else {
                throw AppError.validationFailed("tagNames must be an array of non-empty strings")
            }
            guard let match = all.first(where: {
                $0.name.compare(name, options: .caseInsensitive) == .orderedSame
            }) else {
                throw AppError.validationFailed(
                    "no tag named \"\(name)\" — list current names via /screens/tags")
            }
            resolved.append(match.id)
        }
        var seen = Set<UUID>()
        return resolved.filter { seen.insert($0).inserted }
    }

    /// Parses an optional `kind` param; nil means the key was absent.
    private static func categoryKind(_ params: [String: Any]) throws -> CategoryKind? {
        guard let raw = params["kind"] as? String else { return nil }
        guard let kind = CategoryKind(rawValue: raw) else {
            throw AppError.validationFailed("kind must be \"expense\" or \"income\"")
        }
        return kind
    }

    @MainActor
    private func createCategoryAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let name = (params["name"] as? String)?
            .trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            return (400, Self.errorJSON("name (string) is required"))
        }
        // Name-based lookups (set-category, create-rule) assume names are
        // unambiguous, so refuse duplicates here even though the use case
        // allows them.
        if let clash = try container.categoryRepo.fetchAll().first(where: {
            $0.name.compare(name, options: .caseInsensitive) == .orderedSame
        }) {
            return (400, Self.errorJSON(
                "a category named \"\(clash.name)\" already exists (\(clash.id.uuidString))"))
        }
        var parentId: UUID?
        if params["parentCategoryId"] != nil || params["parentCategoryName"] != nil {
            guard let resolved = try resolveCategory(
                params, idKey: "parentCategoryId", nameKey: "parentCategoryName"),
                try container.categoryRepo.fetch(id: resolved) != nil else {
                return (400, Self.errorJSON("parent category not found"))
            }
            parentId = resolved
        }
        let kind = try Self.categoryKind(params)
        let category = try container.createCategory.execute(.init(
            name: name,
            color: (params["color"] as? String) ?? "indigo",   // NewCategoryViewModel's defaults
            icon: (params["icon"] as? String) ?? "tag.fill",
            parentCategoryId: parentId,
            kind: kind ?? .expense))
        return (200, try Self.encodeJSON([
            "ok": "true", "categoryId": category.id.uuidString, "name": category.name]))
    }

    @MainActor
    private func updateCategoryAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = try resolveCategory(params) else {
            return (400, Self.errorJSON("categoryId (uuid) or categoryName (existing category) is required"))
        }
        let kind = try Self.categoryKind(params)
        let newName = (params["name"] as? String)?.trimmingCharacters(in: .whitespaces)
        if let newName, !newName.isEmpty,
           let clash = try container.categoryRepo.fetchAll().first(where: {
               $0.id != id && $0.name.compare(newName, options: .caseInsensitive) == .orderedSame
           }) {
            return (400, Self.errorJSON(
                "a category named \"\(clash.name)\" already exists (\(clash.id.uuidString))"))
        }
        let updated = try container.updateCategory.execute(.init(
            id: id,
            name: newName,
            color: params["color"] as? String,
            icon: params["icon"] as? String,
            kind: kind))
        return (200, try Self.encodeJSON([
            "ok": "true", "categoryId": updated.id.uuidString, "name": updated.name,
            "kind": updated.kind.rawValue]))
    }

    @MainActor
    private func deleteCategoryAction(_ params: [String: Any]) throws -> (Int, String) {
        let all = try container.categoryRepo.fetchAll()
        guard let id = try resolveCategory(params) else {
            return (400, Self.errorJSON("categoryId (uuid) or categoryName is required"))
        }
        guard let target = all.first(where: { $0.id == id }) else {
            return (400, Self.errorJSON("no category with id \(id.uuidString)"))
        }
        var reassignTo: UUID?
        if params["reassignToId"] != nil || params["reassignToName"] != nil {
            guard let resolved = try resolveCategory(
                params, idKey: "reassignToId", nameKey: "reassignToName"),
                resolved != id,
                all.contains(where: { $0.id == resolved }) else {
                return (400, Self.errorJSON(
                    "reassignToId/reassignToName must identify an existing category other than the one being deleted"))
            }
            reassignTo = resolved
        }
        // Counted before the delete so the response can report the blast
        // radius (the use case reassigns/deactivates but returns nothing).
        let transactionsAffected = try container.transactionRepo
            .fetchAll(filter: TransactionFilter(categoryId: id)).count
        let rulesAffected = try container.getRules.execute(.init(activeOnly: false))
            .filter { $0.action == .setCategory(id) }.count
        try container.deleteCategory.execute(.init(id: id, reassignTo: reassignTo))
        return (200, try Self.encodeJSON(DeleteCategoryActionResponseDTO(
            deleted: target.name,
            reassignedTo: reassignTo.flatMap { rid in all.first { $0.id == rid }?.name },
            transactionsAffected: transactionsAffected,
            rulesAffected: rulesAffected)))
    }

    // MARK: - Tag actions (main actor)

    @MainActor
    private func createTagAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let name = (params["name"] as? String)?
            .trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            return (400, Self.errorJSON("name (string) is required"))
        }
        // Refused for the same reason duplicate category names are: this
        // surface resolves tags by name, so two tags sharing one would be
        // ambiguous everywhere a `tagName` is accepted.
        if let clash = try container.tagRepo.fetchAll().first(where: {
            $0.name.compare(name, options: .caseInsensitive) == .orderedSame
        }) {
            return (400, Self.errorJSON(
                "a tag named \"\(clash.name)\" already exists (\(clash.id.uuidString))"))
        }
        let tag = try container.createTag.execute(.init(name: name))
        return (200, try Self.encodeJSON([
            "ok": "true", "tagId": tag.id.uuidString, "name": tag.name]))
    }

    /// Renames a tag in place. Every transaction keeps it — the rename is
    /// invisible to the ledger, which stores tag ids.
    @MainActor
    private func updateTagAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = try resolveTag(params) else {
            return (400, Self.errorJSON("tagId (uuid) or tagName (existing tag) is required"))
        }
        guard let name = (params["name"] as? String)?
            .trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            return (400, Self.errorJSON("name (string) is required — it is the new name"))
        }
        if let clash = try container.tagRepo.fetchAll().first(where: {
            $0.id != id && $0.name.compare(name, options: .caseInsensitive) == .orderedSame
        }) {
            return (400, Self.errorJSON(
                "a tag named \"\(clash.name)\" already exists (\(clash.id.uuidString))"))
        }
        let updated = try container.updateTag.execute(.init(id: id, name: name))
        return (200, try Self.encodeJSON([
            "ok": "true", "tagId": updated.id.uuidString, "name": updated.name]))
    }

    @MainActor
    private func deleteTagAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = try resolveTag(params) else {
            return (400, Self.errorJSON("tagId (uuid) or tagName (existing tag) is required"))
        }
        guard let target = try container.tagRepo.fetch(id: id) else {
            return (400, Self.errorJSON("no tag with id \(id.uuidString)"))
        }
        // Counted before the delete so the response can report the blast
        // radius (the use case strips the tag off every row and returns void).
        let transactionsAffected = try container.transactionRepo
            .fetchAll(filter: TransactionFilter(tagId: id)).count
        // Unlike delete-category, nothing retargets rules that add this tag:
        // they survive pointing at an id that no longer resolves, so they
        // quietly stop having an effect. Report them so the caller can clean up.
        let rulesAffected = try container.getRules.execute(.init(activeOnly: false))
            .filter { $0.action == .addTag(id) }.count
        try container.deleteTag.execute(.init(id: id))
        return (200, try Self.encodeJSON(DeleteTagActionResponseDTO(
            deleted: target.name,
            transactionsAffected: transactionsAffected,
            rulesAffected: rulesAffected)))
    }

    /// Assigns tags across a batch of transactions. Tags are Cedar's own
    /// annotation, not a bank fact, so — unlike amount/date/merchant — they
    /// stay editable on Plaid-imported rows. Writes through
    /// `UpdateTransactionUseCase`, the same path the transaction sheet uses.
    @MainActor
    private func setTagsAction(_ params: [String: Any]) throws -> (Int, String) {
        let ids = ((params["transactionIds"] as? [Any]) ?? [])
            .compactMap { ($0 as? String).flatMap(UUID.init(uuidString:)) }
        guard !ids.isEmpty else {
            return (400, Self.errorJSON("transactionIds (array of uuids) is required"))
        }
        let mode = (params["mode"] as? String) ?? "replace"
        guard ["replace", "add", "remove"].contains(mode) else {
            return (400, Self.errorJSON("mode must be replace|add|remove"))
        }
        guard let requested = try resolveTags(params) else {
            return (400, Self.errorJSON(
                "tagIds (array of uuids) and/or tagNames (array of existing tag names) is required — pass tagIds:[] with mode:replace to strip every tag"))
        }
        guard !requested.isEmpty || mode == "replace" else {
            return (400, Self.errorJSON("mode \(mode) needs at least one tag"))
        }
        let namesById = Dictionary(uniqueKeysWithValues:
            try container.tagRepo.fetchAll().map { ($0.id, $0.name) })
        var updated = 0
        var unchanged = 0
        var notFound: [String] = []
        for id in ids {
            guard try container.transactionRepo.fetch(id: id) != nil else {
                notFound.append(id.uuidString)
                continue
            }
            let current = try container.getTags.execute(for: id).map(\.id)
            let next: [UUID]
            switch mode {
            case "add":    next = current + requested.filter { !current.contains($0) }
            case "remove": next = current.filter { !requested.contains($0) }
            default:       next = requested
            }
            guard next != current else {
                unchanged += 1
                continue
            }
            _ = try container.updateTransaction.execute(.init(id: id, tagIds: next))
            updated += 1
        }
        return (200, try Self.encodeJSON(SetTagsActionResponseDTO(
            ok: true,
            mode: mode,
            tags: requested.map { namesById[$0] ?? $0.uuidString },
            requested: ids.count,
            updated: updated,
            unchanged: unchanged,
            notFound: notFound.isEmpty ? nil : notFound)))
    }

    // MARK: - Budget actions (main actor)

    /// Resolves a budget from `budgetId`, or from the category it covers
    /// (`categoryId`/`categoryName`). One budget per category, so the category
    /// names it unambiguously — and "the Groceries budget" is how a person
    /// refers to it. Returns nil only when no identifying param was given.
    @MainActor
    private func resolveBudget(_ params: [String: Any]) throws -> Budget? {
        if let id = Self.uuid(params, "budgetId") {
            guard let budget = try container.budgetRepo.fetch(id: id) else {
                throw AppError.validationFailed(
                    "no budget with id \(id.uuidString) — list them via /screens/budgets")
            }
            return budget
        }
        guard let categoryId = try resolveCategory(params) else { return nil }
        guard let budget = try container.budgetRepo.fetch(categoryId: categoryId) else {
            let name = try container.categoryRepo.fetch(id: categoryId)?.name ?? categoryId.uuidString
            throw AppError.validationFailed(
                "\"\(name)\" has no budget — create one via /actions/create-budget")
        }
        return budget
    }

    /// Parses an optional `period` param; nil means the key was absent.
    private static func budgetPeriod(_ params: [String: Any]) throws -> BudgetPeriod? {
        guard let raw = params["period"] as? String else { return nil }
        guard let period = BudgetPeriod(rawValue: raw) else {
            throw AppError.validationFailed(
                "period must be one of \(BudgetPeriod.allCases.map(\.rawValue).joined(separator: "|"))")
        }
        return period
    }

    /// Parses an optional 0–1 alert threshold. The use case enforces the
    /// range; this only rejects values that aren't decimals at all.
    private static func alertThreshold(_ params: [String: Any]) throws -> Decimal? {
        guard params["alertThreshold"] != nil else { return nil }
        guard let parsed = Self.decimal(params, "alertThreshold") else {
            throw AppError.validationFailed(
                "alertThreshold must be a decimal between 0 and 1, e.g. \"0.9\" for 90%")
        }
        return parsed
    }

    @MainActor
    private func createBudgetAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let categoryId = try resolveCategory(params) else {
            return (400, Self.errorJSON("categoryId (uuid) or categoryName (existing category) is required"))
        }
        guard let category = try container.categoryRepo.fetch(id: categoryId) else {
            return (400, Self.errorJSON("no category with id \(categoryId.uuidString)"))
        }
        // Budget spend counts money *out* only, so a budget on an income
        // category would sit at zero forever. The New Budget sheet offers
        // expense categories exclusively; match it rather than write a budget
        // that can never move.
        guard category.kind == .expense else {
            return (400, Self.errorJSON(
                "\"\(category.name)\" is an income category — budgets measure spending, so they only apply to expense categories"))
        }
        // The use case refuses a second budget too, but only generically;
        // naming the existing one lets the caller switch to update-budget.
        if let existing = try container.budgetRepo.fetch(categoryId: categoryId) {
            return (400, Self.errorJSON(
                "\"\(category.name)\" already has a budget (\(existing.id.uuidString)) — edit it via /actions/update-budget"))
        }
        guard let amount = Self.decimal(params, "amount") else {
            return (400, Self.errorJSON(
                "amount is required — a positive decimal string like \"600.00\""))
        }
        var startDate = Date()
        if params["startDate"] != nil {
            guard let parsed = (params["startDate"] as? String).flatMap(Self.parseDate) else {
                return (400, Self.errorJSON("startDate must be YYYY-MM-DD"))
            }
            startDate = parsed
        }
        var endDate: Date?
        if params["endDate"] != nil {
            guard let parsed = (params["endDate"] as? String).flatMap(Self.parseDate) else {
                return (400, Self.errorJSON("endDate must be YYYY-MM-DD"))
            }
            endDate = parsed
        }
        // Weekly/monthly windows snap to the calendar, so an end date would be
        // ignored — say so instead of storing a field that does nothing.
        let period = try Self.budgetPeriod(params) ?? container.preferences.defaultBudgetPeriod
        if period != .custom && endDate != nil {
            return (400, Self.errorJSON(
                "endDate only applies to period \"custom\" — \(period.rawValue) windows snap to the calendar around the date being evaluated"))
        }
        let budget = try container.createBudget.execute(.init(
            categoryId: categoryId,
            amount: amount,
            period: period,
            startDate: startDate,
            endDate: endDate,
            rollover: (params["rollover"] as? Bool) ?? false,
            // 90% is what the New Budget sheet starts at.
            alertThreshold: try Self.alertThreshold(params) ?? Decimal(string: "0.9")!))
        return (200, try Self.encodeJSON(
            budgetDTO(budget, categoryName: category.name, asOf: Date())))
    }

    @MainActor
    private func updateBudgetAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let budget = try resolveBudget(params) else {
            return (400, Self.errorJSON(
                "budgetId (uuid), or categoryId/categoryName of a budgeted category, is required"))
        }
        var amount: Decimal?
        if params["amount"] != nil {
            guard let parsed = Self.decimal(params, "amount") else {
                return (400, Self.errorJSON("amount must be a positive decimal string like \"600.00\""))
            }
            amount = parsed
        }
        let period = try Self.budgetPeriod(params)
        // UpdateBudgetUseCase carries no end date, and a custom budget without
        // one evaluates "start → today" forever — a window that silently grows.
        // Refuse the switch rather than write a budget nobody can reason about.
        if period == .custom && budget.endDate == nil {
            return (400, Self.errorJSON(
                "cannot switch to period \"custom\": this budget has no endDate and update cannot set one — delete it and create a custom budget with an endDate"))
        }
        let updated = try container.updateBudget.execute(.init(
            id: budget.id,
            amount: amount,
            period: period,
            rollover: params["rollover"] as? Bool,
            alertThreshold: try Self.alertThreshold(params)))
        let name = try container.categoryRepo.fetch(id: updated.categoryId)?.name
        return (200, try Self.encodeJSON(
            budgetDTO(updated, categoryName: name, asOf: Date())))
    }

    /// Removes a budget. Nothing else points at one — transactions, categories
    /// and rules are untouched — so unlike delete-category there is no cascade
    /// to preview.
    @MainActor
    private func deleteBudgetAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let budget = try resolveBudget(params) else {
            return (400, Self.errorJSON(
                "budgetId (uuid), or categoryId/categoryName of a budgeted category, is required"))
        }
        let name = try container.categoryRepo.fetch(id: budget.categoryId)?.name
            ?? budget.categoryId.uuidString
        try container.deleteBudget.execute(.init(id: budget.id))
        return (200, try Self.encodeJSON([
            "ok": "true", "deleted": name, "budgetId": budget.id.uuidString,
            "amount": Self.money(budget.amount)]))
    }

    // MARK: - Rule actions (main actor)

    /// Creates a merchant-substring rule. Its single action either sets a
    /// category or adds a tag — naming both would silently drop one, so it is
    /// refused rather than resolved by precedence.
    @MainActor
    private func createRuleAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let merchant = params["merchantContains"] as? String,
              !merchant.trimmingCharacters(in: .whitespaces).isEmpty else {
            return (400, Self.errorJSON("merchantContains (string) is required"))
        }
        let categoryId = try resolveCategory(params)
        let tagId = try resolveTag(params)
        let destinationId = Self.uuid(params, "transferToAccountId")
        guard [categoryId, tagId, destinationId].compactMap({ $0 }).count <= 1 else {
            return (400, Self.errorJSON(
                "a rule carries one action — pass a category, a tag, or transferToAccountId, not several"))
        }
        let action: RuleAction
        let target: String
        if let destinationId {
            guard let destination = try container.accountRepo.fetch(id: destinationId) else {
                return (400, Self.errorJSON("no account with id \(destinationId.uuidString)"))
            }
            action = .transferToAccount(destinationId)
            target = "transfer to \(destination.name)"
        } else if let categoryId {
            action = .setCategory(categoryId)
            target = try container.categoryRepo.fetchAll()
                .first { $0.id == categoryId }?.name ?? "category"
        } else if let tagId {
            action = .addTag(tagId)
            target = try container.tagRepo.fetch(id: tagId)?.name ?? "tag"
        } else {
            return (400, Self.errorJSON(
                "an action is required: categoryId/categoryName (set a category) or tagId/tagName (add a tag)"))
        }
        let name = (params["name"] as? String) ?? "\(merchant) → \(target)"
        let rule = try container.createRule.execute(.init(
            name: name,
            condition: .merchantContains(merchant),
            action: action,
            priority: nil))
        // A transfer rule takes effect at once, like saving one in the app;
        // category rules wait for run-categorization (see the MCP tool).
        if case .transferToAccount = action {
            let linked = try container.applyTransferRules.execute().linked
            return (200, try Self.encodeJSON([
                "ok": "true", "ruleId": rule.id.uuidString, "name": rule.name,
                "transfersRecorded": "\(linked)"]))
        }
        return (200, try Self.encodeJSON([
            "ok": "true", "ruleId": rule.id.uuidString, "name": rule.name]))
    }

    /// Edits a rule in place. Only the fields present in `params` change.
    /// The MCP vocabulary mirrors create-rule — a merchant substring matched
    /// to a category — so `merchantContains` replaces the whole condition and
    /// `category*` replaces the whole action (a way to flatten a compound rule
    /// the UI built into the simple form this surface speaks). `active`
    /// toggles the rule without deleting it. Echoes the same DTO the rules
    /// list returns.
    @MainActor
    private func updateRuleAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = Self.uuid(params, "ruleId") else {
            return (400, Self.errorJSON("ruleId (uuid) is required"))
        }
        guard try container.ruleRepo.fetch(id: id) != nil else {
            return (400, Self.errorJSON("no rule with id \(id.uuidString) — list current rules via /screens/rules"))
        }
        var action: RuleAction?
        let wantsCategory = params["categoryId"] != nil || params["categoryName"] != nil
        let wantsTag = params["tagId"] != nil || params["tagName"] != nil
        guard !(wantsCategory && wantsTag) else {
            return (400, Self.errorJSON(
                "a rule carries one action — pass a category or a tag, not both"))
        }
        if wantsCategory {
            guard let categoryId = try resolveCategory(params) else {
                return (400, Self.errorJSON("categoryId (uuid) or categoryName (existing category) is required"))
            }
            action = .setCategory(categoryId)
        } else if wantsTag {
            guard let tagId = try resolveTag(params) else {
                return (400, Self.errorJSON("tagId (uuid) or tagName (existing tag) is required"))
            }
            action = .addTag(tagId)
        }
        var condition: RuleCondition?
        if let merchant = params["merchantContains"] as? String {
            guard !merchant.trimmingCharacters(in: .whitespaces).isEmpty else {
                return (400, Self.errorJSON("merchantContains cannot be empty"))
            }
            condition = .merchantContains(merchant)
        }
        let updated = try container.updateRule.execute(.init(
            id: id,
            name: params["name"] as? String,
            condition: condition,
            action: action,
            isActive: params["active"] as? Bool))
        let categoriesById = Dictionary(uniqueKeysWithValues:
            try container.categoryRepo.fetchAll().map { ($0.id, $0.name) })
        let tagsById = Dictionary(uniqueKeysWithValues:
            try container.tagRepo.fetchAll().map { ($0.id, $0.name) })
        return (200, try Self.encodeJSON(
            Self.ruleDTO(updated, categoriesById: categoriesById, tagsById: tagsById)))
    }

    /// Removes a rule. Far lighter than deleting a category or account — it
    /// only drops the automation; rows it already categorized keep their
    /// categories, so there is no cascade to preview.
    @MainActor
    private func deleteRuleAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = Self.uuid(params, "ruleId") else {
            return (400, Self.errorJSON("ruleId (uuid) is required"))
        }
        guard let rule = try container.ruleRepo.fetch(id: id) else {
            return (400, Self.errorJSON("no rule with id \(id.uuidString) — list current rules via /screens/rules"))
        }
        try container.deleteRule.execute(.init(id: id))
        return (200, try Self.encodeJSON([
            "ok": "true", "deleted": rule.name, "ruleId": id.uuidString]))
    }

    // MARK: - Account / transaction CRUD actions (main actor)

    /// The Plaid link for a Cedar account, if any — the gate that keeps this
    /// API from deleting bank-synced accounts or editing bank-owned fields.
    @MainActor
    private func plaidLink(accountId: UUID) throws -> PlaidAccountLink? {
        try container.plaidAccountLinkRepo.fetchAll().first { $0.cedarAccountId == accountId }
    }

    /// Parses an optional `type` param; nil means the key was absent.
    private static func accountType(_ params: [String: Any]) throws -> AccountType? {
        guard let raw = params["type"] as? String else { return nil }
        guard let type = AccountType(rawValue: raw) else {
            throw AppError.validationFailed(
                "type must be one of \(AccountType.allCases.map(\.rawValue).joined(separator: "|"))")
        }
        return type
    }

    /// Parses a money param that may arrive as a JSON string ("-12.34",
    /// preferred — survives the round-trip exactly) or a bare number
    /// (stringified before the Decimal so binary-float noise never lands
    /// in the ledger).
    private static func decimal(_ params: [String: Any], _ key: String) -> Decimal? {
        if let s = params[key] as? String {
            return Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
        }
        if let n = params[key] as? NSNumber {
            return Decimal(string: "\(n)")
        }
        return nil
    }

    @MainActor
    private func createAccountAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let name = params["name"] as? String else {
            return (400, Self.errorJSON("name (string) is required"))
        }
        guard let type = try Self.accountType(params) else {
            return (400, Self.errorJSON(
                "type is required: \(AccountType.allCases.map(\.rawValue).joined(separator: "|"))"))
        }
        guard let currency = params["currency"] as? String else {
            return (400, Self.errorJSON("currency (ISO code, e.g. \"CAD\") is required"))
        }
        var opening = Decimal.zero
        if params["openingBalance"] != nil {
            guard let parsed = Self.decimal(params, "openingBalance") else {
                return (400, Self.errorJSON("openingBalance must be a decimal string like \"1234.56\""))
            }
            opening = parsed
        }
        let account = try container.createAccount.execute(.init(
            name: name, type: type, currency: currency, openingBalance: opening))
        return (200, try Self.encodeJSON([
            "ok": "true", "accountId": account.id.uuidString, "name": account.name,
            "type": account.type.rawValue, "currency": account.currency,
            "openingBalance": Self.money(account.openingBalance)]))
    }

    @MainActor
    private func updateAccountAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = Self.uuid(params, "accountId") else {
            return (400, Self.errorJSON("accountId (uuid) is required"))
        }
        // Balance history, drift math and transfer matching all assume a
        // linked account stays in the bank's currency.
        if params["currency"] != nil, let link = try plaidLink(accountId: id) {
            return (400, Self.errorJSON(
                "cannot change the currency of a Plaid-linked account (\(link.plaidAccountName)); name and type are editable"))
        }
        let updated = try container.updateAccount.execute(.init(
            id: id,
            name: params["name"] as? String,
            type: try Self.accountType(params),
            currency: params["currency"] as? String))
        return (200, try Self.encodeJSON([
            "ok": "true", "accountId": updated.id.uuidString, "name": updated.name,
            "type": updated.type.rawValue, "currency": updated.currency]))
    }

    /// Two-step delete: without `confirm:true` it only reports the blast
    /// radius (the use case cascades to every transaction on the account
    /// *plus* partner transfer legs on other accounts). Plaid-linked accounts
    /// are refused outright — the dangling link would leave the next sync in
    /// undefined territory; unlinking is a Settings flow.
    @MainActor
    private func deleteAccountAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = Self.uuid(params, "accountId") else {
            return (400, Self.errorJSON("accountId (uuid) is required"))
        }
        guard let account = try container.accountRepo.fetch(id: id) else {
            return (400, Self.errorJSON("no account with id \(id.uuidString)"))
        }
        if let link = try plaidLink(accountId: id) {
            return (400, Self.errorJSON(
                "\"\(account.name)\" is Plaid-linked (\(link.plaidAccountName)) — deleting it here is not allowed; unlink it in Settings first"))
        }
        let own = try container.transactionRepo.fetchAll(filter: TransactionFilter(accountId: id))
        let partnerLegs = try own.compactMap(\.transferPairId).flatMap { pairId in
            try container.transactionRepo.fetchTransfer(pairId: pairId).filter { $0.accountId != id }
        }
        guard (params["confirm"] as? Bool) == true else {
            return (200, try Self.encodeJSON(DeleteAccountPreviewDTO(
                requiresConfirm: true,
                account: account.name,
                transactionsToDelete: own.count,
                partnerTransferLegsToDelete: partnerLegs.count,
                hint: "Nothing was deleted. Confirm this blast radius with the user, then repeat with confirm:true.")))
        }
        try container.deleteAccount.execute(.init(id: id))
        return (200, try Self.encodeJSON(DeleteAccountActionResponseDTO(
            deleted: account.name,
            transactionsDeleted: own.count,
            partnerTransferLegsDeleted: partnerLegs.count)))
    }

    @MainActor
    private func createTransactionAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let accountId = Self.uuid(params, "accountId") else {
            return (400, Self.errorJSON("accountId (uuid) is required"))
        }
        guard let account = try container.accountRepo.fetch(id: accountId) else {
            return (400, Self.errorJSON("no account with id \(accountId.uuidString)"))
        }
        guard let merchant = params["merchant"] as? String else {
            return (400, Self.errorJSON("merchant (string) is required"))
        }
        guard let amount = Self.decimal(params, "amount") else {
            return (400, Self.errorJSON(
                "amount is required — a signed decimal string like \"-12.34\" (negative = money out)"))
        }
        guard let date = (params["date"] as? String).flatMap(Self.parseDate) else {
            return (400, Self.errorJSON("date (YYYY-MM-DD) is required"))
        }
        let currency = params["currency"] as? String
        if let currency, currency.uppercased() != account.currency.uppercased(),
           !CurrencyConverter.shared.canConvert(from: currency, to: account.currency) {
            return (400, Self.errorJSON(
                "no exchange rate available for \(currency.uppercased()) → \(account.currency); refresh rates in the app first"))
        }
        let transaction = try container.createTransaction.execute(.init(
            accountId: accountId,
            amount: amount,
            date: date,
            merchant: merchant,
            note: params["note"] as? String,
            categoryId: try resolveCategory(params),
            tagIds: try resolveTags(params) ?? [],
            receiptImagePath: nil,
            isRecurring: false,
            recurrenceRule: nil,
            currency: currency))
        // Manual rows have no plaidTransactionId, so sync can never
        // deduplicate them against the bank's copy of the same purchase.
        var warning: String?
        if let link = try plaidLink(accountId: accountId) {
            warning = "\"\(account.name)\" is Plaid-linked (\(link.plaidAccountName)); if the bank later reports this transaction, sync will import a second copy it cannot deduplicate against this manual row."
        }
        return (200, try Self.encodeJSON(CreateTransactionActionResponseDTO(
            ok: true,
            transactionId: transaction.id.uuidString,
            amount: Self.money(transaction.amount),
            currency: account.currency,
            originalAmount: transaction.originalAmount.map(Self.money),
            originalCurrency: transaction.originalCurrency,
            warning: warning)))
    }

    @MainActor
    private func updateTransactionAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = Self.uuid(params, "transactionId") else {
            return (400, Self.errorJSON("transactionId (uuid) is required"))
        }
        guard let existing = try container.transactionRepo.fetch(id: id) else {
            return (400, Self.errorJSON("no transaction with id \(id.uuidString)"))
        }
        // Plaid owns the ledger facts on synced rows; editing amount or date
        // here would silently drift Cedar's balances away from the bank.
        // The merchant is a display label — the app's edit sheet already lets
        // the user rename it — so it stays editable, with a warning that a
        // later Plaid modification of the row restores the bank's name.
        let isPlaid = existing.importSource == "plaid"
        if isPlaid {
            let blocked = ["amount", "date"].filter { params[$0] != nil }
            if !blocked.isEmpty {
                return (400, Self.errorJSON(
                    "this transaction was imported from Plaid; bank-owned fields cannot be edited (rejected: \(blocked.joined(separator: ", "))) — merchant and note are editable, category via /actions/set-category"))
            }
        }
        var amount: Decimal?
        if params["amount"] != nil {
            guard let parsed = Self.decimal(params, "amount") else {
                return (400, Self.errorJSON("amount must be a signed decimal string like \"-12.34\""))
            }
            amount = parsed
        }
        var date: Date?
        if params["date"] != nil {
            guard let parsed = (params["date"] as? String).flatMap(Self.parseDate) else {
                return (400, Self.errorJSON("date must be YYYY-MM-DD"))
            }
            date = parsed
        }
        let currency = params["currency"] as? String
        if currency != nil && amount == nil {
            return (400, Self.errorJSON("currency requires an amount to apply to"))
        }
        if let currency, let account = try container.accountRepo.fetch(id: existing.accountId),
           currency.uppercased() != account.currency.uppercased(),
           !CurrencyConverter.shared.canConvert(from: currency, to: account.currency) {
            return (400, Self.errorJSON(
                "no exchange rate available for \(currency.uppercased()) → \(account.currency); refresh rates in the app first"))
        }
        let updated = try container.updateTransaction.execute(.init(
            id: id,
            amount: amount,
            currency: currency,
            date: date,
            merchant: params["merchant"] as? String,
            note: params["note"] as? String))
        var response = [
            "ok": "true", "transactionId": updated.id.uuidString,
            "merchant": updated.merchant, "amount": Self.money(updated.amount),
            "date": ISO8601DateFormatter().string(from: updated.date)]
        if isPlaid, params["merchant"] != nil {
            response["warning"] = "renamed a Plaid-imported row — if the bank later modifies this transaction, sync restores the bank's merchant name"
        }
        return (200, try Self.encodeJSON(response))
    }

    @MainActor
    private func deleteTransactionAction(_ params: [String: Any]) throws -> (Int, String) {
        guard let id = Self.uuid(params, "transactionId") else {
            return (400, Self.errorJSON("transactionId (uuid) is required"))
        }
        guard let existing = try container.transactionRepo.fetch(id: id) else {
            return (400, Self.errorJSON("no transaction with id \(id.uuidString)"))
        }
        var legsDeleted = 1
        if let pairId = existing.transferPairId {
            legsDeleted = try container.transactionRepo.fetchTransfer(pairId: pairId).count
        }
        try container.deleteTransaction.execute(.init(id: id))
        var warning: String?
        if existing.importSource == "plaid" {
            warning = "deleted a Plaid-imported row — Cedar's balance now diverges from what the bank reports until reconciled"
        }
        return (200, try Self.encodeJSON(DeleteTransactionActionResponseDTO(
            ok: true,
            merchant: existing.merchant,
            amount: Self.money(existing.amount),
            legsDeleted: legsDeleted,
            warning: warning)))
    }

    /// Connections named by `connectionId`, or all of them when absent.
    @MainActor
    private func targetConnections(_ params: [String: Any]) throws -> [PlaidConnection] {
        let all = try container.getPlaidConnections.execute()
        guard let id = Self.uuid(params, "connectionId") else { return all }
        return all.filter { $0.id == id }
    }

    @MainActor
    private func syncAction(_ params: [String: Any]) async throws -> SyncActionResponseDTO {
        let targets = try targetConnections(params)
        guard !targets.isEmpty else {
            throw AppError.validationFailed("No matching Plaid connection")
        }
        var reports: [SyncActionReportDTO] = []
        for connection in targets {
            let report = await container.plaidSyncEngine.sync(connection: connection)
            reports.append(SyncActionReportDTO(
                connectionId: connection.id.uuidString,
                institutionName: connection.institutionName,
                added: report.added, modified: report.modified,
                removed: report.removed, skipped: report.skipped,
                error: report.error))
        }
        // Mirror the app's post-sync backfill so freshly imported rows get
        // categorized the same way a UI-triggered sync would.
        let backfill = try? container.suggestCategories.execute()
        return SyncActionResponseDTO(
            reports: reports,
            backfillCategorized: backfill?.categorized ?? 0)
    }

    @MainActor
    private func reconcileAction(_ params: [String: Any]) async throws -> ReconcileActionResponseDTO {
        let targets = try targetConnections(params)
        guard !targets.isEmpty else {
            throw AppError.validationFailed("No matching Plaid connection")
        }
        var results: [ReconcileActionResultDTO] = []
        for connection in targets {
            let outcome = await container.plaidSyncEngine.reconcileBalances(connection: connection)
            var error: String?
            if case .failed(let message) = outcome { error = message }
            results.append(ReconcileActionResultDTO(
                connectionId: connection.id.uuidString,
                institutionName: connection.institutionName,
                ok: error == nil,
                error: error))
        }
        return ReconcileActionResponseDTO(results: results)
    }

    private static func jsonBody(_ data: Data) -> [String: Any] {
        guard !data.isEmpty else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func uuid(_ params: [String: Any], _ key: String) -> UUID? {
        (params[key] as? String).flatMap(UUID.init(uuidString:))
    }

    // MARK: - Screen builders (main actor)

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
                transfersIn: Self.money(flows.transfersIn),
                transfersOut: Self.money(flows.transfersOut),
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
        if Self.isTrue(query["uncategorized"]) { filter.isUncategorized = true }
        if let acc = query["accountId"], let uuid = UUID(uuidString: acc) { filter.accountId = uuid }
        if let tag = query["tagId"], let uuid = UUID(uuidString: tag) {
            filter.tagId = uuid
        } else if let name = query["tagName"], !name.isEmpty {
            // Throws (400) when the name matches nothing — silently returning
            // the unfiltered ledger would read as "this tag is on everything".
            guard let match = try container.tagRepo.fetchAll().first(where: {
                $0.name.compare(name, options: .caseInsensitive) == .orderedSame
            }) else {
                throw AppError.validationFailed(
                    "no tag named \"\(name)\" — list current names via /screens/tags")
            }
            filter.tagId = match.id
        }
        if let from = query["from"].flatMap(Self.parseDate) {
            // The repo's interval filter is inclusive on both ends; a bare
            // `to` date widens to the end of that day so rows timed later
            // than midnight (manual entries) aren't silently dropped.
            let to = query["to"].flatMap(Self.parseDate).map(Self.endOfDay) ?? Date()
            filter.interval = DateInterval(start: min(from, to), end: max(from, to))
        }
        let limit = Int(query["limit"] ?? "") ?? 200

        var matched = try container.getTransactions.execute(filter: filter)
        if Self.isTrue(query["transfers"]) { matched = matched.filter { $0.transferPairId != nil } }
        if let q = query["q"], !q.isEmpty {
            matched = matched.filter { $0.merchant.localizedCaseInsensitiveContains(q) }
        }
        let accountsById = Dictionary(uniqueKeysWithValues:
            try container.getAccounts.execute().map { ($0.id, $0.name) })
        let categoriesById = Dictionary(uniqueKeysWithValues:
            try container.categoryRepo.fetchAll().map { ($0.id, $0.name) })

        // Tag names are fetched per returned row — the repo has no bulk
        // lookup, and the page is capped by `limit`, so this stays bounded.
        let dtos = try matched.prefix(max(0, limit)).map { t in
            let tagNames = try container.tagRepo.fetchTags(for: t.id)
                .map(\.name)
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            return TransactionDTO(
                id: t.id.uuidString, date: t.date, merchant: t.merchant, amount: Self.money(t.amount),
                accountId: t.accountId.uuidString, accountName: accountsById[t.accountId],
                categoryId: t.categoryId?.uuidString,
                categoryName: t.categoryId.flatMap { categoriesById[$0] },
                isPending: t.isPending, needsReview: t.needsReview,
                importSource: t.importSource, plaidTransactionId: t.plaidTransactionId, note: t.note,
                tags: tagNames.isEmpty ? nil : tagNames,
                transferPairId: t.transferPairId?.uuidString,
                transferSource: t.transferSource?.rawValue, plaidCategory: t.plaidCategory,
                originalAmount: t.originalAmount.map(Self.money),
                originalCurrency: t.originalCurrency)
        }
        var echo: [String: String] = [:]
        for key in ["review", "pending", "accountId", "limit", "transfers", "tagId", "tagName"] where query[key] != nil { echo[key] = query[key] }
        return TransactionsResponseDTO(
            matched: matched.count, returned: dtos.count, filter: echo, transactions: dtos)
    }

    @MainActor
    private func categoriesDTO() throws -> CategoriesResponseDTO {
        let categories = try container.categoryRepo.fetchAll()
        let namesById = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        let dtos = categories
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { c in
                CategoryDTO(
                    id: c.id.uuidString, name: c.name, kind: c.kind.rawValue,
                    parentCategoryName: c.parentCategoryId.flatMap { namesById[$0] },
                    isSystem: c.isSystem)
            }
        return CategoriesResponseDTO(count: dtos.count, categories: dtos)
    }

    /// Tags, alphabetical, each with how many transactions carry it and how
    /// many rules add it. Those counts are the point of the endpoint: they
    /// make a delete's blast radius visible beforehand and show at a glance
    /// which tags have gone stale.
    @MainActor
    private func tagsDTO() throws -> TagsResponseDTO {
        let rules = try container.getRules.execute(.init(activeOnly: false))
        let dtos = try container.getTags.execute()
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { tag in
                TagDTO(
                    id: tag.id.uuidString,
                    name: tag.name,
                    transactionCount: try container.transactionRepo
                        .fetchAll(filter: TransactionFilter(tagId: tag.id)).count,
                    ruleCount: rules.filter { $0.action == .addTag(tag.id) }.count)
            }
        return TagsResponseDTO(count: dtos.count, tags: dtos)
    }

    /// Budgets with their spend as of a date (default today). The evaluated
    /// window is spelled out per budget because weekly/monthly periods snap to
    /// the calendar *around that date* — a caller asking "am I over budget?"
    /// is being answered about this calendar month, not a trailing 30 days,
    /// and can only tell the difference if the window is stated.
    @MainActor
    private func budgetsDTO(query: [String: String]) throws -> BudgetsResponseDTO {
        var asOf = Date()
        if let raw = query["asOf"] {
            guard let parsed = Self.parseDate(raw) else {
                throw AppError.validationFailed("asOf must be YYYY-MM-DD")
            }
            asOf = parsed
        }
        let namesById = Dictionary(uniqueKeysWithValues:
            try container.categoryRepo.fetchAll().map { ($0.id, $0.name) })
        let summaries = try container.getAllBudgetSummaries.execute(.init(asOf: asOf))
        let dtos = summaries
            .map { Self.budgetDTO($0, categoryName: namesById[$0.budget.categoryId], asOf: asOf) }
            .sorted {
                ($0.categoryName ?? $0.id).localizedCaseInsensitiveCompare(
                    $1.categoryName ?? $1.id) == .orderedAscending
            }
        let budgeted = summaries.reduce(Decimal(0)) { $0 + $1.budget.amount }
        let spent = summaries.reduce(Decimal(0)) { $0 + $1.spent }
        return BudgetsResponseDTO(
            count: dtos.count,
            // Budgets carry no currency of their own: spend from any account
            // is converted into the display currency before it is measured.
            currency: AppPreferences.displayCurrencyCode,
            asOf: asOf,
            totalBudgeted: Self.money(budgeted),
            totalSpent: Self.money(spent),
            totalRemaining: Self.money(budgeted - spent),
            budgets: dtos)
    }

    /// One budget → its DTO, summarized as of `asOf`. Used by the create and
    /// update actions so their echo matches the list verbatim.
    @MainActor
    private func budgetDTO(
        _ budget: Budget, categoryName: String?, asOf: Date
    ) throws -> BudgetDTO {
        let summary = try container.getBudgetSummary.execute(
            .init(categoryId: budget.categoryId, asOf: asOf))
        return Self.budgetDTO(summary, categoryName: categoryName, asOf: asOf)
    }

    private static func budgetDTO(
        _ summary: BudgetSummary, categoryName: String?, asOf: Date
    ) -> BudgetDTO {
        let budget = summary.budget
        let window = BudgetSummaryCalculator.interval(for: budget, asOf: asOf)
        return BudgetDTO(
            id: budget.id.uuidString,
            categoryId: budget.categoryId.uuidString,
            categoryName: categoryName,
            amount: Self.money(budget.amount),
            period: budget.period.rawValue,
            windowStart: window.start,
            windowEnd: window.end,
            spent: Self.money(summary.spent),
            remaining: Self.money(summary.remaining),
            percentUsed: Self.percent(summary.percentUsed),
            isOverBudget: summary.isOverBudget,
            rollover: budget.rollover,
            alertThreshold: Self.money(budget.alertThreshold))
    }

    @MainActor
    private func rulesDTO() throws -> RulesResponseDTO {
        let rules = try container.getRules.execute(.init(activeOnly: false))
        let categoriesById = Dictionary(uniqueKeysWithValues:
            try container.categoryRepo.fetchAll().map { ($0.id, $0.name) })
        let tagsById = Dictionary(uniqueKeysWithValues:
            try container.tagRepo.fetchAll().map { ($0.id, $0.name) })
        let dtos = rules.map {
            Self.ruleDTO($0, categoriesById: categoriesById, tagsById: tagsById)
        }
        return RulesResponseDTO(count: dtos.count, rules: dtos)
    }

    /// One rule → its readable DTO. Shared by the rules screen and the
    /// update action so an action's echo matches the list verbatim.
    private static func ruleDTO(
        _ rule: Rule, categoriesById: [UUID: String], tagsById: [UUID: String]
    ) -> RuleDTO {
        let action: String
        switch rule.action {
        case .setCategory(let id): action = "setCategory(\(categoriesById[id] ?? id.uuidString))"
        case .addTag(let id): action = "addTag(\(tagsById[id] ?? id.uuidString))"
        case .setMerchantName(let name): action = "setMerchantName(\(name))"
        case .transferToAccount(let id): action = "transferToAccount(\(id.uuidString))"
        }
        return RuleDTO(
            id: rule.id.uuidString, name: rule.name, condition: Self.describe(rule.condition),
            action: action, priority: rule.priority, isActive: rule.isActive)
    }

    private static func describe(_ condition: RuleCondition) -> String {
        switch condition {
        case .merchantContains(let s): return "merchantContains(\(s))"
        case .noteContains(let s): return "noteContains(\(s))"
        case .amountGreaterThan(let d): return "amountGreaterThan(\(d))"
        case .amountLessThan(let d): return "amountLessThan(\(d))"
        case .accountIs(let id): return "accountIs(\(id.uuidString))"
        case .isExpense: return "isExpense"
        case .isIncome: return "isIncome"
        case .allOf(let subs): return "allOf(\(subs.map(describe).joined(separator: ", ")))"
        }
    }

    /// Read-only pairing suggestions, two tiers: `autoPairs` is exactly what
    /// the next sync's matcher would link on its own; `reviewCandidates` are
    /// plausible manual pairs the matcher must not touch — wires/P2P legs and
    /// cross-currency moves — where a shared bank reference code or an equal
    /// magnitude suggests the two legs are the same money. An agent (or the
    /// user) confirms these via `POST /actions/mark-transfer`.
    @MainActor
    private func transferSuggestionsDTO() throws -> TransferSuggestionsResponseDTO {
        let accounts = try container.getAccounts.execute()
        let accountsById = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let currencyByAccount = accounts.reduce(into: [UUID: String]()) { $0[$1.id] = $1.currency }
        let all = try container.getTransactions.execute(filter: TransactionFilter())
        let unpaired = all.filter { $0.transferPairId == nil && !$0.isPending }

        func legDTO(_ t: Transaction) -> TransferLegDTO {
            TransferLegDTO(
                id: t.id.uuidString, date: t.date, merchant: t.merchant,
                amount: Self.money(t.amount),
                accountName: accountsById[t.accountId]?.name,
                currency: accountsById[t.accountId]?.currency,
                plaidCategory: t.plaidCategory)
        }

        let autoCandidates = unpaired.filter {
            $0.importSource == "plaid" && PlaidSyncEngine.isAutoPairable($0.plaidCategory)
        }
        let autoPairs = PlaidSyncEngine.matchTransferPairs(
            autoCandidates, windowDays: 5, currencyByAccount: currencyByAccount
        ).map { TransferSuggestionDTO(outflow: legDTO($0.0), inflow: legDTO($0.1), reason: "auto: equal amount, same currency, within 5 days") }
        let autoIds = Set(autoPairs.flatMap { [$0.outflow.id, $0.inflow.id] })

        // Manual tier: transfer-class outflows the auto gate skips, matched
        // against any unpaired inflow by shared reference code or equal
        // magnitude within two weeks (mirrors the UI's manual-pair window).
        let window: TimeInterval = 14 * 24 * 60 * 60
        var review: [TransferSuggestionDTO] = []
        let transferish = unpaired.filter {
            PlaidSyncEngine.isTransferCategory($0.plaidCategory) && !autoIds.contains($0.id.uuidString)
        }
        for out in transferish where out.amount < 0 {
            for inflow in unpaired where inflow.amount > 0
                && inflow.accountId != out.accountId
                && !autoIds.contains(inflow.id.uuidString)
                && abs(inflow.date.timeIntervalSince(out.date)) <= window {
                let sharedTokens = PlaidSyncEngine.referenceTokens(in: out.merchant)
                    .intersection(PlaidSyncEngine.referenceTokens(in: inflow.merchant))
                let equalMagnitude = abs(out.amount) == inflow.amount
                    && currencyByAccount[out.accountId] == currencyByAccount[inflow.accountId]
                guard !sharedTokens.isEmpty || equalMagnitude else { continue }
                let reason = sharedTokens.isEmpty
                    ? "equal amount within 14 days (not auto-pairable: \(out.plaidCategory ?? "no category"))"
                    : "shared bank reference \(sharedTokens.sorted().joined(separator: ", "))"
                review.append(TransferSuggestionDTO(
                    outflow: legDTO(out), inflow: legDTO(inflow), reason: reason))
            }
        }

        return TransferSuggestionsResponseDTO(
            autoPairs: autoPairs,
            reviewCandidates: Array(review.prefix(50)))
    }

    @MainActor
    private func plaidDTO() throws -> PlaidResponseDTO {
        let connections = try container.getPlaidConnections.execute()
        let accountsById = Dictionary(uniqueKeysWithValues:
            try container.getAccounts.execute().map { ($0.id, $0.name) })
        let liveBalances = try container.getAccountBalance.executeAll()
        let dtos = try connections.map { c -> PlaidConnectionDTO in
            let links = try container.plaidAccountLinkRepo.fetch(connectionId: c.id)
            let linkDTOs = links.map { l -> PlaidAccountLinkDTO in
                let live = liveBalances[l.cedarAccountId]
                // Positive drift = Cedar reads higher than the bank; either
                // way non-zero means transactions are missing or duplicated.
                var drift: Decimal?
                if let live, let known = l.lastKnownBalance { drift = live - known }
                return PlaidAccountLinkDTO(
                    plaidAccountId: l.plaidAccountId, plaidAccountName: l.plaidAccountName,
                    plaidAccountType: l.plaidAccountType, plaidAccountSubtype: l.plaidAccountSubtype,
                    cedarAccountId: l.cedarAccountId.uuidString, cedarAccountName: accountsById[l.cedarAccountId],
                    cedarLiveBalance: live.map { Self.money($0) },
                    bankReportedBalance: l.lastKnownBalance.map { Self.money($0) },
                    bankBalanceSyncedAt: l.lastBalanceSyncAt,
                    drift: drift.map { Self.money($0) })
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
            nonAccountNetWorth: nw.assetsTotal - nw.liabilitiesTotal,
            valueSnapshots: try container.getAccountValueHistory.execute()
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
        let to = query["to"].flatMap(Self.parseDate).map(Self.endOfDay) ?? now
        let interval = DateInterval(start: min(from, to), end: max(from, to))
        let kind: CategoryKind = (query["kind"] == "income") ? .income : .expense

        let rows = try container.getSpendingByCategory.execute(
            .init(interval: interval, includeSubcategories: true, kind: kind))
        let total = rows.reduce(Decimal.zero) { $0 + $1.amount }
        // The report only sums categorized rows. Surface how many same-sign,
        // non-transfer rows it skipped so a caller doesn't read `total` as
        // the whole picture (an uncategorized leg can be the half of a pair
        // that would have offset a categorized one).
        let uncategorizedCount = try container.getTransactions
            .execute(filter: TransactionFilter(interval: interval, isUncategorized: true))
            .filter { $0.transferPairId == nil && (kind == .expense ? $0.amount < 0 : $0.amount > 0) }
            .count
        let rowDTOs = rows.map { r in
            SpendingRowDTO(
                categoryId: r.category.id.uuidString, categoryName: r.category.name,
                amount: Self.money(r.amount), percentOfTotal: Self.percent(r.percentOfTotal))
        }
        return SpendingResponseDTO(
            from: interval.start, to: interval.end, kind: kind.rawValue,
            total: Self.money(total), rows: rowDTOs,
            uncategorizedCount: uncategorizedCount)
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

    /// Money is serialized as a decimal *string* so an agent never has to
    /// reason about float rounding or sign ambiguity, and rounded to cents.
    /// Stored amounts are already 2dp so rounding is a no-op for them; the
    /// figures that need it are the *converted* ones (spend and balances
    /// folded into the display currency), where Decimal division leaves 30+
    /// significant digits that read as precision Cedar does not have. Matches
    /// the Double overload below.
    private static func money(_ d: Decimal) -> String {
        var value = d
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return "\(rounded)"
    }

    /// Double overload for chart-geometry values (net-worth history points),
    /// rounded to cents so float noise never leaks into the JSON. C-locale
    /// `%f` (no locale arg) always emits a `.` separator — safe for JSON.
    private static func money(_ d: Double) -> String { String(format: "%.2f", d) }

    /// A ratio (0.6869…) as a rounded percentage string ("68.7"). The raw
    /// Decimal division repeats for most amounts and no caller needs thirty
    /// significant digits of it.
    private static func percent(_ ratio: Decimal) -> String {
        var scaled = ratio * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 1, .plain)
        return "\(rounded)"
    }

    private static func isTrue(_ s: String?) -> Bool { s == "true" || s == "1" }

    /// Local start-of-day, not UTC: the UI formats dates in the local zone,
    /// so a UTC-midnight row renders one day early everywhere west of
    /// Greenwich. Local parsing keeps agent-created rows on the day asked for.
    /// The last instant of `date`'s day — makes a bare `to=YYYY-MM-DD`
    /// inclusive of the whole day under the repo's closed interval filter.
    private static func endOfDay(_ date: Date) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        return (calendar.date(byAdding: .day, value: 1, to: start) ?? start).addingTimeInterval(-1)
    }

    private static func parseDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    // MARK: - Minimal HTTP

    private struct Request {
        let method: String
        let target: String
        let body: Data
    }

    /// Reads the request head (line + headers) byte-wise until CRLF CRLF,
    /// then `Content-Length` bytes of body. Head capped at 32 KiB and body at
    /// 1 MiB — far beyond anything a local agent sends, small enough that a
    /// misbehaving client can't balloon the app.
    private static func readRequest(_ fd: Int32) -> Request? {
        var head = [UInt8]()
        var byte: UInt8 = 0
        while head.count < 32_768 {
            let n = recv(fd, &byte, 1, 0)
            if n <= 0 { return nil }
            head.append(byte)
            if head.count >= 4, head.suffix(4) == [0x0D, 0x0A, 0x0D, 0x0A] { break }
        }
        let headString = String(decoding: head, as: UTF8.self)
        let lines = headString.split(separator: "\r\n", omittingEmptySubsequences: true)
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        let method = parts.first.map(String.init) ?? ""
        let target = parts.count > 1 ? String(parts[1]) : "/"

        var contentLength = 0
        for line in lines.dropFirst() {
            let kv = line.split(separator: ":", maxSplits: 1)
            if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                contentLength = min(Int(kv[1].trimmingCharacters(in: .whitespaces)) ?? 0, 1_048_576)
            }
        }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while body.count < contentLength {
            let n = recv(fd, &buffer, min(buffer.count, contentLength - body.count), 0)
            if n <= 0 { break }
            body.append(contentsOf: buffer[0..<n])
        }
        return Request(method: method, target: target, body: body)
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
        case 504: return "Gateway Timeout"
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
            guard let key = kv.first.map(String.init)?.replacingOccurrences(of: "+", with: "%20").removingPercentEncoding, !key.isEmpty else { continue }
            let value = kv.count > 1 ? (String(kv[1]).replacingOccurrences(of: "+", with: "%20").removingPercentEncoding ?? "") : ""
            result[key] = value
        }
        return result
    }
}

// MARK: - Ledger sync

extension DebugServer {
    @MainActor
    fileprivate func cloudSyncStatus() throws -> CloudSyncDTO {
        let sync = container.cloudSync
        return CloudSyncDTO(
            enabled: sync.isEnabled,
            working: sync.isWorking,
            lastSyncedAt: sync.lastSyncedAt,
            error: sync.errorMessage,
            needsRejoin: sync.needsRejoin,
            server: sync.server.absoluteString,
            ledger: PlaidEnvironment.current.syncLedgerName,
            outbox: try container.syncStore.outboxEntries().count,
            appliedGeneration: sync.appliedGeneration,
            offer: sync.offer?.rawValue,
            canUseKeychain: sync.canUseKeychain)
    }

    /// The Settings → Sync buttons. They start work and return; poll
    /// `/cloud-sync` for the outcome.
    @MainActor
    fileprivate func cloudSyncAction(_ params: [String: Any]) throws -> (Int, String) {
        let sync = container.cloudSync
        switch params["mode"] as? String {
        case "this-device": sync.turnOnWithThisDevice()
        case "adopt": sync.turnOnWithSyncedLedger()
        case "now": sync.syncNow()
        case "off": sync.turnOff()
        default:
            return (400, Self.errorJSON("mode must be this-device, adopt, now or off"))
        }
        return (200, try Self.encodeJSON(cloudSyncStatus()))
    }
}

private struct CloudSyncDTO: Encodable {
    let enabled: Bool
    let working: Bool
    let lastSyncedAt: Date?
    let error: String?
    let needsRejoin: Bool
    let server: String
    let ledger: String
    let outbox: Int
    let appliedGeneration: Int
    let offer: String?
    /// False in an unsigned build, which can't reach the iCloud Keychain.
    let canUseKeychain: Bool
}

// MARK: - Response DTOs

private struct HealthDTO: Encodable {
    let ok: Bool
    let environment: String
    let databaseFile: String
    /// False while a long action or query occupies the main actor — other
    /// endpoints will queue behind it until this returns to true.
    let mainActorResponsive: Bool
    /// Identify *which* instance answered: after a relaunch, an unchanged
    /// pid/launchedAt means a stale instance still holds the port (its
    /// replacement's bind() failed) and is serving an old build.
    let pid: Int32
    let launchedAt: Date
    /// The running executable's build time (mtime). Changes every rebuild, so
    /// a client can verify a fix is actually deployed: if `builtAt` predates
    /// the fix's commit, this instance is a stale build regardless of routes.
    let builtAt: Date?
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
    /// Gross per-direction transfer legs (positive magnitudes); their
    /// difference is `transfersNet`, kept for the balance identity.
    let transfersIn: String
    let transfersOut: String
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
    /// Tag names, alphabetical; absent when the row carries none.
    let tags: [String]?
    let transferPairId: String?
    /// "manual" | "auto" — manual pairs survive sync's reconcile pass.
    let transferSource: String?
    let plaidCategory: String?
    /// What the user entered when the row was denominated in another
    /// currency; `amount` is always the converted, account-currency figure.
    let originalAmount: String?
    let originalCurrency: String?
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
    let cedarLiveBalance: String?
    let bankReportedBalance: String?
    let bankBalanceSyncedAt: Date?
    /// `cedarLiveBalance − bankReportedBalance`; non-zero means the ledger
    /// and the bank disagree (missing or duplicated transactions).
    let drift: String?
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
    /// 0–100, one decimal place.
    let percentOfTotal: String
}

private struct SpendingResponseDTO: Encodable {
    let from: Date
    let to: Date
    let kind: String
    let total: String
    let rows: [SpendingRowDTO]
    /// Rows in range with no category — excluded from `total`.
    let uncategorizedCount: Int
}

private struct DBQueryDTO: Encodable {
    let columns: [String]
    let rowCount: Int
    let rows: [[String?]]
}

private struct CategoryDTO: Encodable {
    let id: String
    let name: String
    let kind: String
    let parentCategoryName: String?
    let isSystem: Bool
}

private struct CategoriesResponseDTO: Encodable {
    let count: Int
    let categories: [CategoryDTO]
}

private struct TagDTO: Encodable {
    let id: String
    let name: String
    /// How many transactions carry this tag — a delete strips it from each.
    let transactionCount: Int
    /// How many rules add this tag; a delete leaves them pointing at nothing.
    let ruleCount: Int
}

private struct TagsResponseDTO: Encodable {
    let count: Int
    let tags: [TagDTO]
}

private struct BudgetDTO: Encodable {
    let id: String
    let categoryId: String
    let categoryName: String?
    let amount: String
    /// weekly | monthly | custom
    let period: String
    /// The window this budget was measured over. Weekly/monthly snap to the
    /// calendar around the `asOf` date; custom uses the budget's own dates.
    let windowStart: Date
    let windowEnd: Date
    /// Positive magnitude of expenses in the window, display currency.
    let spent: String
    /// amount − spent; negative when over budget.
    let remaining: String
    /// 0–100+, one decimal place. Over 100 means over budget.
    let percentUsed: String
    let isOverBudget: Bool
    /// Stored on the budget and editable, but Cedar does not act on either of
    /// these yet: nothing carries an underspend forward and no alert fires.
    let rollover: Bool
    let alertThreshold: String
}

private struct BudgetsResponseDTO: Encodable {
    let count: Int
    /// Display currency. Budgets carry none of their own — spend from every
    /// account is converted into this before being measured.
    let currency: String
    let asOf: Date
    let totalBudgeted: String
    let totalSpent: String
    let totalRemaining: String
    let budgets: [BudgetDTO]
}

private struct RuleDTO: Encodable {
    let id: String
    let name: String
    let condition: String
    let action: String
    let priority: Int
    let isActive: Bool
}

private struct RulesResponseDTO: Encodable {
    let count: Int
    let rules: [RuleDTO]
}

private struct TransferLegDTO: Encodable {
    let id: String
    let date: Date
    let merchant: String
    let amount: String
    let accountName: String?
    let currency: String?
    let plaidCategory: String?
}

private struct TransferSuggestionDTO: Encodable {
    let outflow: TransferLegDTO
    let inflow: TransferLegDTO
    let reason: String
}

private struct TransferSuggestionsResponseDTO: Encodable {
    /// What the next sync's matcher would pair automatically.
    let autoPairs: [TransferSuggestionDTO]
    /// Plausible manual pairs (wires, P2P, cross-currency) for confirmation
    /// via `POST /actions/mark-transfer`.
    let reviewCandidates: [TransferSuggestionDTO]
}

private struct SyncActionReportDTO: Encodable {
    let connectionId: String
    let institutionName: String
    let added: Int
    let modified: Int
    let removed: Int
    let skipped: Int
    let error: String?
}

private struct SyncActionResponseDTO: Encodable {
    let reports: [SyncActionReportDTO]
    let backfillCategorized: Int
}

private struct ReconcileActionResultDTO: Encodable {
    let connectionId: String
    let institutionName: String
    let ok: Bool
    let error: String?
}

private struct ReconcileActionResponseDTO: Encodable {
    let results: [ReconcileActionResultDTO]
}

/// Dry-run response for delete-account: the blast radius, nothing deleted.
private struct DeleteAccountPreviewDTO: Encodable {
    let requiresConfirm: Bool
    let account: String
    let transactionsToDelete: Int
    /// Transfer legs on *other* accounts that go with them — the cascade the
    /// caller is least likely to expect.
    let partnerTransferLegsToDelete: Int
    let hint: String
}

private struct DeleteAccountActionResponseDTO: Encodable {
    let deleted: String
    let transactionsDeleted: Int
    let partnerTransferLegsDeleted: Int
}

private struct CreateTransactionActionResponseDTO: Encodable {
    let ok: Bool
    let transactionId: String
    /// Stored amount, always in the account's currency (`currency`).
    let amount: String
    let currency: String
    /// Echo of the entered figure when it was denominated in another
    /// currency and converted on save.
    let originalAmount: String?
    let originalCurrency: String?
    /// Set when the target account is Plaid-linked: the bank may later sync
    /// the same purchase as a duplicate this manual row can't absorb.
    let warning: String?
}

private struct DeleteTransactionActionResponseDTO: Encodable {
    let ok: Bool
    let merchant: String
    let amount: String
    /// 2 when the row was a transfer leg and its partner was deleted too.
    let legsDeleted: Int
    let warning: String?
}

private struct DeleteCategoryActionResponseDTO: Encodable {
    let deleted: String
    /// Name of the category the transactions/rules moved to; nil means they
    /// became uncategorized and re-entered the review queue.
    let reassignedTo: String?
    let transactionsAffected: Int
    let rulesAffected: Int
}

private struct DeleteTagActionResponseDTO: Encodable {
    let deleted: String
    let transactionsAffected: Int
    /// Rules that added this tag. They are left in place pointing at a tag
    /// that no longer exists, so they stop having any effect.
    let rulesAffected: Int
}

private struct SetTagsActionResponseDTO: Encodable {
    let ok: Bool
    let mode: String
    /// The tags that were applied, by name, in the order they were resolved.
    let tags: [String]
    let requested: Int
    let updated: Int
    /// Rows that already carried exactly this set — no write was made.
    let unchanged: Int
    /// Transaction ids that matched nothing; the rest still went through.
    let notFound: [String]?
}

private struct NotFoundDTO: Encodable {
    let error: String
    let routes: [String]
}
#endif

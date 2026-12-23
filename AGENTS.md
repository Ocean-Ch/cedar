# Agent Guide — Cedar

Cedar is a local-first macOS/iOS finance app (SwiftUI + GRDB/SQLite). See
`CLAUDE.md` and `docs/` for architecture. This file covers the **debug
introspection API** an agent can use to verify screen data without
screenshots or manual entry.

## Skills

Agent skills live in `skills/<name>/SKILL.md`: plain Markdown with a short
front-matter header (`name`, `description`), so any agent can read them.
That folder is the only real copy. Each skill is symlinked from the folders
agent tools scan:

- `.claude/skills/<name>` for Claude Code
- `.agents/skills/<name>` for Codex and other Agent Skills tools

To add a skill, create `skills/<name>/SKILL.md`, then:

```bash
ln -s ../../skills/<name> .claude/skills/<name>
ln -s ../../skills/<name> .agents/skills/<name>
```

Current skills:

- `skills/cedar-setup/`: walk a user through installing Cedar, setting up
  Plaid bank sync, and connecting the MCP server.
- `skills/swiftui-pro/`: review SwiftUI code for modern APIs,
  maintainability, and performance.

## Sandbox + debug API

Two things are gated behind the **`Cedar-Sandbox`** Xcode scheme (declared in
`project.yml`, not the gitignored `.xcodeproj`):

| Env var | Effect |
|---|---|
| `CEDAR_PLAID_ENV=sandbox` | Plaid → sandbox host; isolated DB `cedar-sandbox.sqlite` + Keychain namespace (see `PlaidEnvironment`). Never touches production data. |
| `CEDAR_DEBUG_API=1` | Starts the read-only `DebugServer` on `http://127.0.0.1:8722` (DEBUG builds only, loopback only). |

Running the plain **`Cedar`** scheme uses real data and starts **no** server.

There is also a **`Cedar-Mock`** scheme for a populated demo without Plaid:

| Env var | Effect |
|---|---|
| `CEDAR_PLAID_ENV=mock` | Isolated DB `cedar-mock.sqlite` + Keychain namespace. On first launch, `MockDataSeeder` fills it with two years of synthetic **multi-currency (CAD + USD)** data — accounts, transactions, transfers, brokerage values that trend upward, budgets, and a cached FX snapshot. It is what the README screenshots show. No-op if that DB already has data. |

`make mock` builds + launches it (seeding on first run); `make reset-mock-db`
wipes it to reseed. See "Mock demo data" below.

### Start it

Run the `Cedar-Sandbox` scheme from Xcode (or launch the built binary with both
env vars). Confirm it's up:

```bash
curl -s http://127.0.0.1:8722/health
# { "ok": true, "environment": "sandbox", "databaseFile": "cedar-sandbox.sqlite", ... }
```

Override the port with `CEDAR_DEBUG_API=9000` (values ≥1024 are treated as a port;
`1`/`true` mean "on, default port 8722").

## Read endpoints (`GET`, JSON)

| Endpoint | Returns |
|---|---|
| `/health` | env, live DB file, route list |
| `/screens/accounts` | accounts + **live** balances (opening + Σ posted transactions) |
| `/screens/account-flows?range=1M\|3M\|1Y\|5Y\|all` | per-account windowed cash-flow decomposition behind each card's IN/OUT: `startBalance`, `inflow`, `outflow`, `transfersNet`, `netChange` (posted-only, each account's own currency). Identity: `liveBalance == startBalance + inflow − outflow + transfersNet`. Default `range=1M` matches the Accounts screen. |
| `/screens/transactions?review=true&uncategorized=true&accountId=<uuid>&pending=true&transfers=true&from=YYYY-MM-DD&to=YYYY-MM-DD&q=<merchant>&tagId=<uuid>\|tagName=<name>&limit=200` | filtered transactions with account/category names, `tags` (names, omitted when none), `importSource`, `needsReview`, signed `amount`, `transferPairId`, `plaidCategory`. `transfers=true` → only paired transfers; `q` → case-insensitive merchant substring; an unknown `tagName` → HTTP 400 rather than an unfiltered ledger |
| `/screens/categories` | categories with `kind` (`expense`/`income`), parent, `isSystem` |
| `/screens/tags` | tags with `transactionCount` and `ruleCount` — a delete's blast radius, and which tags have gone stale |
| `/screens/budgets?asOf=YYYY-MM-DD` | budget vs. actual per category: `amount`, `spent`, `remaining`, `percentUsed` (0–100+), `isOverBudget`, plus totals. Each row states the `windowStart`/`windowEnd` it was measured over — weekly/monthly snap to the **calendar** period containing `asOf` (default today), so a low `percentUsed` early in a month is expected, not good news |
| `/screens/rules` | categorization rules (condition, action, priority, active); `addTag` actions resolve to the tag's name |
| `/screens/plaid` | connections, `syncStatus`, `lastErrorMessage`, account links — each link carries `bankReportedBalance` (Plaid, signed, snapshotted at every sync), `cedarLiveBalance`, and their `drift` (non-zero ⇒ missing/duplicated transactions) |
| `/suggest/transfer-pairs` | pairing suggestions: `autoPairs` (what the next sync would link) + `reviewCandidates` (wires/P2P/cross-currency legs with evidence — shared bank reference codes, equal amounts) |
| `/reports/networth` | net worth + line-item breakdown |
| `/reports/networth-history` | daily net-worth series — the exact points the dashboard chart plots/hovers (`date` + display-currency `amount`). Final point equals `/reports/networth`'s `netWorth`. |
| `/reports/spending?from=YYYY-MM-DD&to=YYYY-MM-DD&kind=expense\|income` | category spend totals |
| `/db/tables` | user table names |
| `/db/query?sql=SELECT...` | raw read-only SQL (SELECT/WITH/EXPLAIN only; writes → HTTP 400) |

Money is serialized as decimal **strings** (e.g. `"-12.34"`) rounded to cents —
no float or sign ambiguity. Stored amounts are already 2dp; the rounding
matters for *converted* figures (spend and balances folded into the display
currency), where Decimal division would otherwise emit 30+ digits of precision
Cedar does not have. Percentages (`percentUsed`, `percentOfTotal`) are 0–100
with one decimal. Dates are ISO-8601. `transaction` is a SQL reserved word, so
quote it: `/db/query?sql=SELECT * FROM "transaction" LIMIT 5`. Percent-encode
spaces as `%20` (the parser does not treat `+` as a space).

## Action endpoints (`POST /actions/*`, JSON body)

Every mutation goes through the same use case or engine entry point the UI
uses — the debug surface adds no second write path to the ledger. On the
production scheme these mutate **real data**.

| Endpoint | Body | Does |
|---|---|---|
| `/actions/sync` | `{connectionId?}` | Plaid sync (one or all connections) + categorization backfill |
| `/actions/reconcile-balances` | `{connectionId?}` | rewrite opening balances so live balances match the bank right now |
| `/actions/mark-transfer` | `{firstId, secondId}` | pair two transactions as an internal transfer (different accounts, or an exact reversal within one account) |
| `/actions/unmark-transfer` | `{id}` | unpair (either leg's id) |
| `/actions/set-category` | `{transactionId, categoryId \| categoryName \| clear:true}` | categorize (stamps `manual`, clears review) |
| `/actions/mark-seen` | `{ids: [uuid]}` | acknowledge review rows without categorizing |
| `/actions/create-rule` | `{merchantContains, categoryId \| categoryName \| tagId \| tagName, name?}` | create a merchant→category **or** merchant→tag rule (one action per rule; naming both is refused) |
| `/actions/update-rule` | `{ruleId, name?, merchantContains?, categoryId? \| categoryName? \| tagId? \| tagName?, active?}` | edit a rule; `category*`/`tag*` replaces the whole action |
| `/actions/delete-rule` | `{ruleId}` | drop the automation (categorized rows keep their categories) |
| `/actions/run-categorization` | `{scope?: backlog\|reapply}` | run the pipeline over existing rows |
| `/actions/create-category` | `{name, kind?, color?, icon?, parentCategoryId? \| parentCategoryName?}` | create a category (duplicate names refused — this surface resolves by name) |
| `/actions/update-category` | `{categoryId \| categoryName, name?, kind?, color?, icon?}` | rename/restyle |
| `/actions/delete-category` | `{categoryId \| categoryName, reassignToId? \| reassignToName?}` | delete; transactions move to `reassignTo` or become uncategorized |
| `/actions/create-tag` | `{name}` | create a tag (duplicate names refused) |
| `/actions/update-tag` | `{tagId \| tagName, name}` | rename; transactions keep it (the ledger stores ids) |
| `/actions/delete-tag` | `{tagId \| tagName}` | strip it from every transaction; rules that add it are **not** cleaned up — they survive pointing at nothing (reported as `rulesAffected`) |
| `/actions/set-tags` | `{transactionIds: [uuid], tagIds? \| tagNames?, mode?: replace\|add\|remove}` | bulk attach/detach; tags are Cedar-owned, so they stay editable on Plaid rows. `tagIds: []` + `replace` strips every tag |
| `/actions/create-budget` | `{categoryId \| categoryName, amount, period?, startDate?, endDate?, rollover?, alertThreshold?}` | one budget per **expense** category; `period` defaults to the user's preference, `custom` requires an `endDate` |
| `/actions/update-budget` | `{budgetId \| categoryId \| categoryName, amount?, period?, rollover?, alertThreshold?}` | dates are not editable — switching an open-ended budget to `custom` is refused |
| `/actions/delete-budget` | `{budgetId \| categoryId \| categoryName}` | nothing else points at a budget, so there is no cascade |
| `/actions/create-account` | `{name, type, currency, openingBalance?}` | create a manual account |
| `/actions/update-account` | `{accountId, name?, type?, currency?}` | rename/retype (currency refused on Plaid-linked) |
| `/actions/delete-account` | `{accountId, confirm?}` | omit `confirm` for a dry-run blast-radius preview; Plaid-linked accounts refused |
| `/actions/create-transaction` | `{accountId, date, amount, merchant, note?, categoryId? \| categoryName?, tagIds? \| tagNames?, currency?}` | record a manual row |
| `/actions/update-transaction` | `{transactionId, amount?, currency?, date?, merchant?, note?}` | edit; amount/date refused on Plaid rows (merchant + note editable) |
| `/actions/delete-transaction` | `{transactionId}` | delete (both legs when it is a transfer) |

## MCP server

`mcp/server.mjs` wraps this API as MCP tools (`cedar_health`,
`cedar_transactions`, `cedar_sync`, `cedar_mark_transfer`, `cedar_query`, …)
for use from Claude Code or any MCP client. Registered project-wide in
`.mcp.json`; one-time setup: `cd mcp && npm install`. The Cedar app must be
running with `CEDAR_DEBUG_API` for the tools to work — `cedar_health` reports
which environment (production vs sandbox/mock) is live.

## Example: verify a Plaid sandbox sync

```bash
B=http://127.0.0.1:8722
curl -s $B/screens/plaid                              # connection present? syncStatus "idle"?
curl -s "$B/screens/transactions?review=true&limit=5" # imported rows land in the review queue
curl -s $B/screens/accounts                           # balances rolled up correctly
```

## Reset sandbox data

```bash
make reset-sandbox-db   # removes cedar-sandbox.sqlite; leaves real cedar.sqlite untouched
```

## Mock demo data

Populate an isolated database with synthetic multi-currency data (no Plaid, no
network) and open the app on it:

```bash
make mock               # regen project → build Cedar-Mock → launch (seeds cedar-mock.sqlite if empty)
make reset-mock-db      # wipe cedar-mock.sqlite to reseed; leaves real cedar.sqlite untouched
```

The seed (`Cedar/Debug/MockDataSeeder.swift`, `#if DEBUG`) runs only under the
`Cedar-Mock` scheme and only on an empty DB. It writes through the app's real
repositories, so every row is schema-correct. Verify via the debug API (also
enabled by the scheme):

```bash
curl -s http://127.0.0.1:8722/health           # "environment": "mock", "databaseFile": "cedar-mock.sqlite"
curl -s http://127.0.0.1:8722/screens/accounts # mix of CAD + USD accounts
curl -s http://127.0.0.1:8722/reports/networth # CAD balances converted into the display currency
```

## Notes

- The API reads through the app's real use cases/ViewModels, so it reflects what
  screens actually render — not just raw rows.
- DEBUG-only: `DebugServer.swift` / `DebugQueryService.swift` are wrapped in
  `#if DEBUG` and never ship in Release.
- Run `xcodegen generate` after editing `project.yml` **and** after any change to
  the set of files under `Cedar/` — including pulling someone else's commits.
  `project.yml` globs the source directories, so a stale `.xcodeproj` silently
  omits new files and the build fails with `cannot find type 'X' in scope`
  (plus misleading argument-mismatch errors at call sites). The `.xcodeproj` is
  generated and gitignored, so it drifts per-machine.

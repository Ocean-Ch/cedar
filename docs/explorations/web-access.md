# Exploration — Cedar on the web (and off the Mac)

> **Status: exploration only. Not a committed plan, and not near-term work.**
> This records an idea that was looked into in December 2026 so the
> reasoning and the test results aren't lost. Nothing here is scheduled, and
> no code depends on it. If it is ever picked up, re-check every fact below
> against the source first: the code will have moved on.

## The question

Can Cedar be checked on demand from a phone or any browser, without the
Mac being on, for $0 — given there is no paid Apple Developer account, so the
iOS app can't be installed on a phone except through 7-day free sideloading?

## Constraints

- **$0 running cost.** A ~$10/yr domain is the one tolerated exception.
- **No paid Apple account.** That rules out TestFlight and CloudKit, and
  leaves only the 7-day free sideload for running the iOS app on a real phone.
- **Real financial data and Plaid access tokens.** Leaking them is the main
  risk to design around.
- **Local-first is negotiable.** The README, `product.md` and `roadmap.md`
  describe Cedar as local-first with no server. That was a choice, not a hard
  rule, and those docs can be rewritten if this direction is taken.

## Options considered

| Option | Verdict |
|---|---|
| Sideload the iOS app with a free Apple ID | Works today, $0, no new code. Rejected for now because the app stops opening every 7 days. |
| Mac serves a web page, reached over Tailscale | Cheap, and data never leaves your devices. Rejected because the Mac must stay on and awake. |
| Mac pushes an encrypted snapshot that a static page decrypts | No server holds tokens. But data is only as fresh as the last time the Mac synced. |
| Rewrite the backend in TypeScript on Cloudflare Workers | Best free platform and security, but means rewriting ~10k lines of tricky logic in a second language. |
| AWS | Not really $0 for this: new accounts get credits that expire, and the always-free parts (Lambda, DynamoDB) would mean replacing SQLite. |
| **Run Cedar's own Swift core as a server** | **Leading idea.** Reuses the existing code. See below. |

A paid Apple account ($99/yr) would change this: the iOS app could be
installed without the 7-day limit, and CloudKit would become an option for sync.

## The leading idea

1. **Extract a `CedarCore` Swift package** (Domain, UseCases, Helpers,
   Repositories, Database, Plaid, Exchange). The Mac app, iOS app and server
   all depend on it.
2. **A Swift server** (Vapor or Hummingbird) on a free Linux VM. It runs the
   core against its own SQLite file, pulls from Plaid on a schedule, and serves
   a mobile web UI plus a small JSON API. The UI is plain server-rendered HTML;
   the Swift UI does not port to the web.
3. **Login is Cloudflare Tunnel + Cloudflare Access (both free).** The site
   lives at a real domain, Cloudflare requires a Google or email-code login for
   one allowed address before any request reaches the server, and the VM opens
   no inbound ports. No hand-written password auth.
4. **Hosting:** Oracle Cloud "Always Free" is the most plausible free VM that
   can run Swift. Check its current terms first: signup needs a card, and idle
   free instances can be reclaimed.

### Making server and iCloud swappable

The plan isn't to make repositories talk to a server: that would block every
screen on the network, and the codebase is synchronous by design. Instead:

- **Every device keeps its local SQLite database**, as today.
- **A `SyncBackend` protocol** moves the user's own edits between devices:
  `push(changes)` / `pull(since:)`. Planned implementations:
  - `NoSyncBackend`: today's behaviour.
  - `CedarServerBackend`: talks to the server.
  - `CloudKitBackend`: only if a paid Apple account ever exists.
- **Bank data doesn't need syncing.** Every consumer pulls the same Plaid
  items and converges on the unique `plaidTransactionId` index. What has to
  travel is what the user authored: categories, rules, budgets, transfer links,
  manual rows.
- **Groundwork already exists.** Migration 011 added an `updatedAt` stamp,
  maintained by triggers, to every table that carries user intent, explicitly
  for Mac↔iPhone sync. Its guard lets a sync engine write a remote timestamp
  without the trigger overwriting it. With a single user, "latest `updatedAt`
  wins per row" is a sufficient conflict rule.
- **Missing pieces:**
  - **Deletes:** there are no tombstones, so a delete can't be synced yet.
  - **Change tracking:** there's no outbox or change feed.

A second, smaller seam is **who pulls from Plaid**: every device for itself (as
today, since the phone must work standalone), or only the server, with
everything else pulling from it.

### Secrets

- **Today:** `PlaidKeychainService` is a concrete struct with no protocol,
  backed by iCloud Keychain.
- **What's needed:** a `SecretStore` protocol, with Keychain behind it on Apple
  devices and an encrypted table on the server.
- **On the server:**
  - The Plaid client secret and one master key come from the environment (a
    root-only file), never the database or git.
  - Access tokens are stored encrypted with that master key, so a copied DB
    file is useless on its own.
- **If they leak:** Transactions and Investments tokens can read data but
  can't move money, and they're useless without the client secret. Both can be
  rotated or removed from the Plaid dashboard.
- **No extra Plaid slots:** the server reuses existing access tokens, so it
  costs no new Items. The free plan's 10-Item limit still applies.

## Linux test (2026-12-02)

Cedar's core folders and the existing test suite were copied into a
standalone package and built in a `swift:6.3-noble` container with GRDB 7.10.0.

**Result: the core compiles on Linux, and 222 of 223 existing tests pass**:
transfer pairing, reconciliation, categorization, Plaid page application,
investments and reports, all against real in-memory SQLite. The one excluded
test checks `BankSyncCoordinator` summary wording, which is UI-layer code.

What it took, all in the scratch copy only:

1. `PlaidAPIClient` and `ExchangeRateProvider` need
   `#if canImport(FoundationNetworking) import FoundationNetworking #endif`.
2. `PlaidKeychainService` (Security framework) and `PlaidOAuth`
   (AuthenticationServices) were replaced with stand-ins. This is the
   `SecretStore` seam above; the server needs only `PlaidOAuth`'s constants.
3. `PlaidSyncEngine` is `@MainActor` because the UI watches its connection
   status. Removing that changed no test outcome. In a real extraction, the UI
   would hop to the main actor itself.
4. `DependencyContainer` mixes core and UI wiring (`ThemeManager`,
   `BankSyncCoordinator`, the debug server). It needs splitting into a core
   container and an app-only part.

Test-harness only: Linux XCTest crashes when it discovers `@MainActor`
`XCTestCase` classes, so the Plaid test classes need a different isolation
approach to run in Linux CI.

## Known issues to solve before building

- **Time zones.** Calendar-day dates are stored at *local* midnight
  (Migration 010), in whatever zone the machine is in. A server running in UTC
  would shift days. Either pin the server's `TZ` to the user's zone or store
  calendar dates zone-free.
- **Preferences.** `AppPreferences` and the "credentials exist" flag live in
  `UserDefaults`. That works on Linux, but these are per-machine settings, not
  synced data, so decide which of them should sync.
- **Plaid cursors.** Each consumer keeps its own `/transactions/sync` cursor
  in its own DB, so the server is just another consumer. Known trap: accounts
  skipped while unmapped are lost once the cursor moves past them, and only a
  Re-import recovers them. Map accounts first.
- **Plaid OAuth linking.** New bank links would stay on the Mac (Hosted Link in
  `ASWebAuthenticationSession`). The server only uses tokens that already
  exist; it never runs Link.

## Open questions

- Is the server the source of truth, or just one more replica?
- Read-only web first, or edits from day one?
- Does Oracle's free tier hold up long-term, or is a ~$5/mo VM acceptable after all?
- Is the iOS app still worth maintaining if the web works well on a phone?

## If this is ever picked up

Rewrite the local-first wording in `README.md`, `docs/product.md`,
`docs/roadmap.md` (Phase 3), `CLAUDE.md` and `AGENTS.md`, and turn this file
into a spec under `docs/specs/`.

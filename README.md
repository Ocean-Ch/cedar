# Cedar

A local-first personal finance app for macOS and iPhone, written in Swift and SwiftUI on top of GRDB/SQLite.

Cedar is not a budgeting tracker. It is a quiet, premium surface where you grow a financial record over time — accounts, a transaction ledger, categories, budgets, and net worth — with everything stored in a single SQLite file on your own machine. It works fully offline. Bank sync is optional, and it runs on your own Plaid keys.

<p align="center">
  <img src="docs/screenshots/mac-dashboard.png" alt="Cedar on macOS — Dashboard" width="840">
</p>

<p align="center">
  <img src="docs/screenshots/ios-dashboard.png" alt="Cedar on iPhone — Dashboard" width="252">
  &nbsp;&nbsp;
  <img src="docs/screenshots/ios-budgets.png" alt="Cedar on iPhone — Budgets" width="252">
</p>

<p align="center"><sub>macOS Dashboard, and the iPhone Dashboard and Budgets screens. All three run the seeded demo ledger (<code>make mock</code>) — no real data.</sub></p>

---

## What it does today

- **Accounts** — chequing, savings, credit, investment, and cash accounts, each in its own currency, with per-period composition, inflow/outflow, and a sparkline.
- **Transactions** — log manually or pull from a linked bank; one category and any number of tags per transaction; filter by date, category, or tag.
- **Categories and tags** — system defaults seeded on first launch, plus your own with colors and icons. One category per transaction keeps budgets and charts cleanly partitioned; tags are the freeform cross-cutting layer.
- **Auto-categorization** — incoming transactions are categorized from Plaid's personal-finance categories and from user-defined rules, editable in a Rules screen.
- **Budgets** — per-category budgets (weekly, monthly, or a custom range) with an alert threshold, optional rollover, and live utilization rings.
- **Net worth** — derived live from the ledger, with a range-selectable trajectory chart. Nothing is cached; every aggregate is computed from transactions.
- **Bank sync (optional)** — Plaid, on your own API keys. See [Bank sync](#bank-sync-bring-your-own-plaid-keys).

Backend-ready but not yet surfaced: assets, liabilities, CSV import/export, recurring transactions. See [`docs/roadmap.md`](docs/roadmap.md).

## Design

Cedar's visual language is a forest-floor palette, Cormorant Garamond for wealth aggregates, Inter for transactional data, tonal surface shifts instead of borders, and generous whitespace. The macOS app and the iPhone app share every layer below the view — the phone is a from-scratch phone design, not a reflowed desktop. The reasoning is in [`docs/product.md`](docs/product.md) and [`docs/ios-migration.md`](docs/ios-migration.md).

## Architecture

```
View  →  ViewModel  →  UseCase  →  Repository  →  Database
                          ↑
                       Helpers (stateless, pure)
```

Arrows are one-way. Use cases are single-operation structs that depend only on repository protocols, so business logic is testable without a database and storage is swappable without a rewrite. `import GRDB` appears only under `Repositories/GRDB/` and `Database/`. Money is `Decimal`, never `Double`. Migrations are immutable once merged.

The same service layer is what agents drive — the UI has no privileged path into the data. Full invariants and the "how to add things" guide: [`docs/architecture.md`](docs/architecture.md).

## Getting started

Requirements: macOS 15+, Xcode 16+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

The Xcode project is generated, not checked in, so generate it first:

```bash
xcodegen generate
```

Then open `Cedar.xcodeproj` and pick a scheme:

| Scheme | Database | Notes |
| --- | --- | --- |
| `Cedar` | `cedar.sqlite` | The real macOS app. |
| `Cedar-Mock` | `cedar-mock.sqlite` | Seeds synthetic multi-currency demo data on first launch. |
| `Cedar-Sandbox` | `cedar-sandbox.sqlite` | Plaid sandbox host, isolated Keychain namespace. |
| `CedarMobile` | `cedar-mock.sqlite` | The iPhone app in the simulator. |

Each non-default scheme keeps its own database, so demo and sandbox runs never touch your real ledger.

To build and launch the demo app in one step:

```bash
make mock
```

Seeding is skipped on a non-empty database, so a demo ledger seeded months ago will show an empty current month. `make reset-mock-db && make mock` reseeds it. Other targets: `reset-db`, `reset-sandbox-db`, `clean-derived`.

## Bank sync: bring your own Plaid keys

Cedar has no backend and no vendor account of its own. If you want automatic transaction import, you register with [Plaid](https://plaid.com) yourself, paste your own `client_id` and secret into Settings, and Cedar stores them in your Keychain. Requests go from your machine straight to Plaid — nothing is proxied through a server, and there are no shared credentials to leak. Linking runs through Plaid Hosted Link in an `ASWebAuthenticationSession`; per-connection access tokens live in the iCloud Keychain, not in `cedar.sqlite`.

The tradeoff is that Plaid bills *you* directly, so it's worth knowing the shape of the pricing before you link anything.

### What it costs

Two things to understand first:

**An Item is a login, not an account.** Plaid's docs are explicit: *"An Item represents a login at a financial institution."* One login that exposes your chequing, savings, and credit card is a **single Item**. Billing counts Items, so the number that matters is how many *banks* you connect, not how many accounts you see in Cedar.

**Transactions is a subscription, not a metered call.** An Item accrues a monthly fee for as long as a valid access token exists, whether or not you sync that month. Removing the Item ends the charge.

| Plan | Cost | Limit |
| --- | --- | --- |
| Sandbox | Free | Unlimited, but fake data only (`Cedar-Sandbox`) |
| Trial | **Free** | **10 Production Items**, real bank data |
| Pay as you go | Per-Item, no minimum | Unlimited |
| Growth / Custom | Minimum spend, annual commitment | Unlimited |

**For most personal use this costs nothing.** The Trial plan gives real production data at no cost up to 10 Items, and it bundles the products Cedar uses (Transactions, Balance, Auth, Identity, Liabilities, Investments, and more). A typical setup — a main bank, a second bank, a credit card issuer, a brokerage — is four Items. You would need ten separate financial institutions before the cap is a problem.

Trial is available to new Plaid teams in the US and Canada created on or after 2026-04-15, on accounts that have not already applied for Production access.

Past 10 Items you move to Pay as you go, which has no minimum spend. Plaid does not publish list prices, so treat the following as an order-of-magnitude estimate from community-reported rates (commonly around $0.30 per Item per month for Transactions, with reports ranging up to $3.00 depending on volume and contract):

| Bank logins | Plan | Estimated monthly |
| --- | --- | --- |
| 1–10 | Trial | $0 |
| 12 | Pay as you go | ~$3.60 |
| 20 | Pay as you go | ~$6.00 |
| 50 | Pay as you go | ~$15.00 |

Your actual rate appears in the Plaid dashboard once you apply for Production access. Confirm it there before assuming any number above.

Cedar is built to stay on the cheap side of that meter. Sync uses [`/transactions/sync`](https://plaid.com/docs/api/products/transactions/#transactionssync) and `/accounts/get`, both covered by the per-Item subscription. Endpoints billed per call — `/transactions/refresh`, `/accounts/balance/get` — are deliberately kept off every automatic path, so a background sync can never quietly run up a bill.

**Getting set up:** [create a Plaid account](https://dashboard.plaid.com/signup) → [Quickstart](https://plaid.com/docs/quickstart/) → [API keys](https://dashboard.plaid.com/developers/keys) → paste them into Cedar's Settings. Start with `Cedar-Sandbox` and Plaid's sandbox credentials to see the flow end to end without touching a real bank. Pricing details: [plans](https://support.plaid.com/hc/en-us/articles/16110502116887-What-are-Plaid-s-prices-and-pricing-plans-and-how-do-they-differ) · [billing model](https://plaid.com/docs/account/billing/) · [free usage](https://support.plaid.com/hc/en-us/articles/16194695660311-Can-I-use-Plaid-for-free).

## Tests

```bash
xcodebuild test -scheme Cedar -destination 'platform=macOS'
```

Use cases are tested against mock repositories; repositories run against an in-memory GRDB instance. Quit any running Cedar app first — a running instance makes the test runner hang before it connects.

## Agent interface

Debug builds launched with `CEDAR_DEBUG_API=1` expose a loopback introspection API on `http://127.0.0.1:8722`, including read-only SQL over `/db/query`. `mcp/server.mjs` wraps it as an MCP server so an agent can read accounts, transactions, budgets, and reports — and, where allowed, drive sync, categorization, and CRUD through the same use cases the UI calls.

```bash
node mcp/server.mjs
```

The API is DEBUG-only and bound to loopback. It is a development tool, not a shipped feature.

## Docs

| Doc | What's in it |
| --- | --- |
| [`docs/product.md`](docs/product.md) | Product identity, visual language, UX principles |
| [`docs/architecture.md`](docs/architecture.md) | Layering, hard rules, how to add things |
| [`docs/reference.md`](docs/reference.md) | Domain model and service layer shape |
| [`docs/ios-migration.md`](docs/ios-migration.md) | The iPhone design and how to verify it |
| [`docs/roadmap.md`](docs/roadmap.md) | Where the project is and what's next |

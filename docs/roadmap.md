# Cedar — Roadmap

> Status-focused. Where the project is, what's next, what's deferred. For "what does this do today," read `product.md`. For "how is it built," read `architecture.md`.

---

## Guiding principles

- **Local-first, cloud-ready** — the app works fully offline; sync is additive, never required.
- **Contract-driven** — the service layer (use cases) is the single way to drive Cedar, whether the caller is a person, a test, or an AI agent.
- **Platform-first, not platform-only** — macOS today, iOS without a logic rewrite.
- **Defer complexity** — don't build what isn't needed yet, but don't design into a corner.

---

## Phase 0 — Foundation ✅

Domain model, architecture pattern (use cases + thin repositories), folder layout, error model, GRDB chosen and validated. Coding conventions written down.

## Phase 1 — Core macOS app

### 1A — Backend ✅
Full schema and migrations. Repository protocols and GRDB implementations for every entity. Every documented use case implemented and wired into `DependencyContainer`.

### 1B — Core UI ✅
Design system (tokens for color, typography, spacing, radius). Atomic and composite component libraries. Five screens shipped and reachable from the sidebar: Dashboard, Accounts (titled "Holdings"), Transactions, Categories, Budgets. Create/edit flows for Transaction, Account, Category. Hover-reveal action vocabulary. Net worth chart with range selector. Budget utilization rings. Category distribution panels.

### 1C — Budget editing, Assets, Liabilities, Rules UI — next
Surface backend work that already exists. **New Budget / Edit Budget flow** — the Budgets tab reads and displays utilization but currently has no path to create or edit a budget; this is the most user-visible gap. Net-worth-relevant entities (Asset, Liability) need creation, list, and valuation flows. Rules need a management screen so users can express auto-categorization without code.

### 1D — Import/Export, multi-currency, recurring — after 1C
CSV import flow (the use case exists; the screen does not). Export to CSV/JSON. Currency conversion for net worth aggregation across accounts in different currencies. Surface the recurring-transaction modeling that already lives in the domain layer.

### Cross-cutting — running alongside 1C / 1D
- Fill out the use case test grid (today's coverage is sparse).
- Resolve the known cleanup items listed in `architecture.md` (sidebar duplication, segmented-pill picker extraction, the `AppButton`/`PillButton` overlap once forms are next touched).

**Deliverable for Phase 1:** a complete, usable macOS app — accounts, transactions, categories, budgets, assets, liabilities, rules, import/export — no server required.

---

## Phase 2 — iOS port

Add an iOS target to the same Xcode project. Adapt navigation and touch targets. Share the service layer and database verbatim. Optional: Face ID, haptics, widgets.

**Deliverable:** Cedar on iPhone, sharing all logic with the Mac version.

---

## Phase 3 — Cloud sync

Either CloudKit (Apple path: conflict resolution, iCloud backup) or a lightweight backend (cross-platform path: Postgres, sync API, offline queue). This is where the synchronous service-layer surface migrates to `async throws`.

**Deliverable:** changes on Mac appear on iPhone and vice versa.

---

## Phase 4 — Agent contract

Formalize the service layer as a typed command/query interface external callers can drive. Embed a local server or define an RPC/tool-call interface. Define the action vocabulary (CreateTransaction, CategorizeTransaction, QueryTransactions, …). Auth, permissioning, and an audit trail.

**Deliverable:** a documented, testable contract that any system — including an LLM — can talk to.

---

## Phase 5 — AI integration

Receipt OCR (Vision + LLM extraction). Natural-language transaction entry. Anomaly detection, budget forecasting, recurring-transaction detection, rule suggestions. AI asset valuation (user provides metadata → AI estimates current value → user can always override). External agent orchestration via the Phase 4 contract.

**Deliverable:** Cedar can be driven by voice, text, photo, or external agent — without compromising the editorial restraint of the visual layer.

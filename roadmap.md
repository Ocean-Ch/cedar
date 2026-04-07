# Budget App — Project Roadmap

> **Note:** This is a high-level overview for orientation purposes — for AI agents, collaborators, and future reference. All phases, decisions, and scope are preliminary and subject to change. Do not treat anything here as locked in.

---

## Guiding Principles

- **Local-first, cloud-ready** — app works fully offline; sync is additive, not required
- **Contract-driven** — a clean service layer is the single point of interaction for UI, tests, and AI agents
- **Platform-first, not platform-only** — start macOS, expand to iOS without a rewrite
- **Defer complexity** — don't build what you don't need yet, but don't design yourself into a corner

---

## Phase 0 — Foundation & Architecture ✅

*Goal: Make decisions that won't need to be undone later.*

- Define the core domain model (Account, Transaction, Category, Tag, Budget, Rule, Asset, Liability)
- Choose architecture pattern: use cases + thin repositories (no service-to-service dependencies)
- Define the service layer contract — repository protocols and use case list
- Choose and validate the database (GRDB selected)
- Set up project structure and folder layout
- Define coding conventions and error handling patterns

**Deliverable:** ✅ Running app that writes and reads a single transaction from local SQLite storage.

---

## Phase 1 — Core App (macOS)

*Goal: A genuinely useful budgeting app on one platform.*

- **1A — Backend Layer** ✅ — Full schema + migrations for all entities, repository protocols + GRDB implementations, all use cases for every domain including budgeting logic, reports, import/export, and RuleEngine. All backend logic for Phase 1 is complete.
- **1B — Core UI** — Design system, component library, and primary screens (Dashboard, Accounts, Transactions, Categories, New Transaction). See `ui-build-plan.md` for the detailed step-by-step build sequence.
  - **1B-i — Design System** — Translate all design tokens (colors, fonts, spacing) from `designs/` into SwiftUI constants. App shell `NavigationSplitView` scaffold.
  - **1B-ii — Atomic Components** — Individual UI pieces built and Xcode-previewed in isolation: `AppButton`, `AppTextField`, `SidebarNavItem`, `StatCard`, `TagChip`, `FilterPill`, `SectionHeader`.
  - **1B-iii — Composite Components** — Assembled pieces: `TransactionRow`, `AccountCard`, `CategoryCard`, `BudgetProgressBar`, `SpendingChart` (using Swift Charts).
  - **1B-iv — Screens + ViewModels** — One screen at a time, each with its own ViewModel that connects to existing Use Cases. Order: Dashboard → Accounts → Transactions → Categories → New Transaction.
  - **1B-v — Navigation & Wiring** — Connect all screens into the `NavigationSplitView` shell. Sidebar selection drives content area. Deep links and modal sheets.
- **1C — Budgeting UI** — Budget setup screens, spend tracking views, alerts, reports (spending by category, over time, budget vs actual)
- **1D — Assets, Liabilities & Import/Export UI** — Net worth screen, asset/liability management, CSV import flow, export

**Deliverable:** A complete, usable macOS budgeting app — no server required.

---

## Phase 2 — iOS Port

*Goal: Same app, new form factor — minimal logic rewrite.*

- Add iOS target to the same Xcode project
- Adapt UI for mobile (navigation, touch targets, smaller screen)
- Shared service layer and database — no duplication of business logic
- Platform-specific features: Face ID, haptics, widgets (optional)

**Deliverable:** App running on iPhone, sharing all logic with the macOS version.

---

## Phase 3 — Cloud Sync & Backend

*Goal: Data lives on all your devices, not just one.*

- **Option A (Apple path):** CloudKit integration, conflict resolution, iCloud backup
- **Option B (cross-platform path):** Lightweight backend, PostgreSQL, REST/GraphQL sync API, offline queue

**Deliverable:** Changes on Mac appear on iPhone and vice versa.

---

## Phase 4 — Agent Contract & AI Readiness

*Goal: Expose the service layer so external actors (including AI) can drive the app.*

- Formalize the service layer as a typed command/query interface
- Embed a local HTTP server or define an RPC/tool-call interface
- Define the full action vocabulary (CreateTransaction, CategorizeTransaction, QueryTransactions, etc.)
- Auth/permission model for external callers
- Logging and audit trail for agent actions

**Deliverable:** A documented, testable contract that any system — including an LLM — can talk to.

---

## Phase 5 — AI Integration

*Goal: Agents and automation that feel native.*

- **5A — Receipt Processing:** Camera/photo picker, OCR (Apple Vision), LLM-based extraction with confidence scoring
- **5B — Intent-Based Actions:** Natural language input → service layer commands, ambiguity handling
- **5C — Proactive Insights:** Anomaly detection, budget forecasting, recurring transaction detection, rule suggestions
- **5D — Agent API:** Expose Phase 4 contract to external LLM orchestration, webhook support

**Deliverable:** App can be driven by voice, text, photo, or external agent.
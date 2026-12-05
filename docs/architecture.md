# Cedar — Architecture

> This describes how the code is organized, how layers talk to each other, and the rules a contributor (human or agent) must follow when adding or changing code. Specific syntax, types, and method names live in the source — read them there. This doc encodes the *invariants*.

---

## Layering

```
View  →  ViewModel  →  UseCase  →  Repository  →  Database
                          ↑
                       Helpers (stateless, pure)
```

The arrows are one-way. **Nothing reaches down more than one layer, and nothing reaches up at all.**

- **Views** own only their `ViewModel` and local UI state (e.g., editing focus, hover, a sheet's open/closed bit). They render and dispatch.
- **ViewModels** are `@Observable` (iOS 17+ / macOS 14+) classes. They own use cases, expose state the View binds to, and translate user intents into use case calls.
- **Use Cases** are `struct`s with a single `execute()` method. Each one owns one operation. They contain the business logic and validate input. They depend only on **repository protocols** — never on other use cases, never on GRDB.
- **Repository Protocols** are pure-Swift interfaces with no GRDB imports. They describe what storage can do, not how.
- **Repository Implementations** (`GRDB*Repository`) live behind the protocols. Only this layer knows about SQLite or GRDB.
- **Helpers** are stateless, pure functions (`RuleEngine`, `CSVParser`, `RecurrenceCalculator`, `CurrencyConverter`). Shared freely between use cases.

The single point where these layers are wired together is `App/DependencyContainer.swift`. UI receives only the use cases it needs — never the container itself, never a repository directly.

### Why this shape

It lets us:

- **Test business logic without a database** — use cases get mock repositories.
- **Test repositories without UI** — against an in-memory GRDB instance.
- **Swap storage** — protocols are GRDB-free, so a future CloudKit or REST backend is an additive change, not a rewrite.
- **Expose the same surface to AI agents** — the service layer (use cases + their inputs/outputs) is already the API. Phase 4 wraps it in an RPC; the interface is already shaped right.

---

## Folder map

```
Cedar/
├── App/                ← @main entry, ContentView, DependencyContainer
├── Domain/             ← plain Swift structs, no UI, no DB imports
│   └── Supporting/     ← enums, AppError, filter & input value types
├── Repositories/
│   ├── Protocols/      ← contracts (zero GRDB)
│   └── GRDB/           ← concrete implementations
├── Database/           ← AppDatabase + Migrations/
├── UseCases/           ← one folder per domain, one file per operation
├── Helpers/            ← stateless pure functions
├── Plaid/              ← Plaid API client and the bank sync engine
├── Sync/               ← ledger sync between devices: engine, keys, server client (docs/sync.md)
└── UI/
    ├── DesignSystem/   ← AppColors, AppFonts, AppSpacing — single source of truth for tokens
    ├── Components/
    │   ├── Atomic/     ← single-purpose pieces (AppButton, PillButton, FilterPill…)
    │   └── Composite/  ← assembled pieces (TransactionRow, AccountCard, TreeRingChart…)
    ├── Modifiers/      ← reusable view modifiers (HoverRevealActions)
    ├── Shell/          ← SidebarView and other chrome
    └── Screens/        ← one folder per screen, each with View + ViewModel

Tests/
├── Mocks/              ← mock repository implementations
├── UseCaseTests/       ← inject mocks, exercise business logic
├── RepositoryTests/    ← run against in-memory GRDB
└── SyncTests/          ← two devices syncing through an in-memory server

server/sync/            ← the sync server: a Cloudflare Worker over D1
```

---

## Hard rules

These are non-negotiable. If a change appears to require breaking one, surface it for discussion rather than working around it.

### One type per file

A file's name matches the type it contains. `CreateTransactionUseCase.swift` contains `CreateTransactionUseCase` and only `CreateTransactionUseCase`. Input and Output structs for a use case are defined *inside* that use case (nested types), not in sibling files. The exception is small private value-types used only by one struct.

### No use case calls another use case

If two use cases would share logic, extract a function into `Helpers/`. Use cases must remain independent operations — this is what keeps them testable in isolation and what makes them safe to expose as agent-callable commands.

### No UI imports GRDB. No use case imports GRDB.

Only `Repositories/GRDB/` and `Database/` import GRDB. Use the search: `grep -rn "import GRDB" Cedar/` should only return matches under those two paths.

### All errors are `AppError`

Every repository method and every use case `execute()` throws `AppError`. Never throw raw `Error`, never invent a new per-domain error type, never use `fatalError` outside of test fixtures. UI may swallow with `try?` *only* when the failure is genuinely non-critical and the fallback is intentional.

### Validate before acting

Use cases validate input at the top of `execute()` before any repository call. Failures throw `AppError.validationFailed(String)` with a user-readable reason. Repositories trust that what they receive is valid.

### Decimal for money, never Double

`Decimal` for any monetary amount, any percentage that the user sees, any balance. `Double` is acceptable for chart geometry (pixels, ratios) and other transient UI math, but not for anything persisted or displayed as currency.

### Migrations are immutable

Migrations under `Database/Migrations/` are numbered sequentially (`Migration_001_…`, `Migration_002_…`). Once merged, a migration is never edited — only superseded by a new one. The numbered ordering is the canonical history.

### Tokens, not literals

Color, font, spacing, and radius literals are forbidden in screen and component code. Everything goes through `AppColors`, `AppFonts`, `AppSpacing`, `AppRadius`. If a screen needs a value the design system doesn't have, the right move is to add a token, not to inline a hex code.

### Async strategy

Today, everything is synchronous (`throws`, no `async`). When sync (Phase 3+) or AI valuation (Phase 5) introduces network I/O, repository protocols and use case `execute()` methods will gain `async` at that point. **Do not pre-emptively add `async` to things that don't need it.** The surface should evolve in step with the requirement.

---

## How to add things

### A new use case

1. Add the file under `Cedar/UseCases/{Domain}/{Verb}{Noun}UseCase.swift`.
2. Inject only the repository protocols you need; define `Input` and `Output` as nested types.
3. Validate first, then act. Throw `AppError`.
4. Wire it into `DependencyContainer.swift` as a `lazy var`.
5. Add a test under `Tests/UseCaseTests/{Domain}/` using the relevant mocks.

### A new field on a domain model

1. Update `Domain/{Model}.swift`.
2. Add a new migration `Database/Migrations/Migration_NNN_…swift` (never edit an existing one).
3. Update the GRDB repository extension to read/write the new column.
4. Update any use case input/output that should expose the field.
5. If the table syncs between devices, the same migration must drop and recreate that table's `<table>_sync_update` trigger so the new column counts as a change (see `Migration_013_CloudSync` and docs/sync.md). Columns that are per-device go in `GRDBSyncStore`'s local-columns list instead.

### A new query

1. Add the method to the repository **protocol** in `Repositories/Protocols/` first.
2. Implement it in the GRDB repository.
3. Call it from a use case — never from a ViewModel or View.

### A new screen

1. Create `UI/Screens/{Screen}/` with `{Screen}View.swift` and `{Screen}ViewModel.swift`.
2. ViewModel owns the use cases. View owns the ViewModel and local UI state only.
3. Compose from existing `UI/Components/Atomic` and `Composite` first. Add new components only when a pattern is genuinely reusable across screens — one-off layouts live inline.
4. Wire the screen into the sidebar in `App/ContentView.swift` and `App/ContentView.swift`'s `SidebarDestination` enum.

### A new component

A component earns a place in `Components/Atomic` or `Components/Composite` if it appears on two or more screens *or* if it encapsulates a meaningfully reusable concern. One-off layouts stay inline in the screen file. Every component file ships with an Xcode `#Preview`.

---

## Testing posture

- Use cases — tested with mock repositories that store state in arrays. Cover the validation paths, the happy path, and at least one failure mode.
- Repositories — tested against a real in-memory GRDB instance built via `AppDatabase.makeInMemory()`. Not mocked.
- Helpers — pure unit tests.

Test names follow `test_{operation}_{condition}_{outcome}`, e.g. `test_createTransaction_withEmptyMerchant_throwsValidationError`. Each test is independent; no shared mutable state between tests.

**Current state:** test coverage is sparse. Filling out the use case test grid is a Phase 1 follow-up — see `roadmap.md`.

---

## Known cleanup

Items that work today but violate a principle above. Worth fixing opportunistically; not blocking.

*Currently empty.* When something starts to feel like debt — a pattern duplicated across three places, a shape that resists the rules above, a primitive used in two contradictory roles — record it here so the next contributor can pick it up.

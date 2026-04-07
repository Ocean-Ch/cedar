# Budget App — Coding Conventions

> **Note:** Preliminary. These conventions exist to keep the codebase consistent across human and AI contributors. AI agents should follow these exactly unless a specific file or PR explicitly overrides a rule.

---

## Swift Style

Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/) as the baseline. Overrides and additions are listed below.

### Naming
- Types and protocols: `UpperCamelCase` — `CreateTransactionUseCase`, `AccountRepositoryProtocol`
- Variables, functions, parameters: `lowerCamelCase` — `currentBalance`, `fetchActive()`
- Protocol names for repositories end in `Protocol` — `TransactionRepositoryProtocol`
- Use case names follow `{Verb}{Noun}UseCase` — `DeleteBudgetUseCase`
- Boolean properties/vars should read as assertions — `isRecurring`, `isSystem`, `isPending`
- Avoid abbreviations — `transactionRepository` not `txRepo`, `identifier` not `id` in function labels (but `id` is fine as a property name)

### Types
- Prefer `struct` over `class` for domain models and use case inputs/outputs — value semantics are safer and more predictable
- Use `class` for repositories and `DependencyContainer` — they hold shared mutable state or a live database connection; `lazy var` on a struct requires `mutating` which breaks shared-instance use
- Use `enum` for all fixed sets of values (`AccountType`, `AppError`, `BudgetPeriod`) — never raw strings
- Prefer `Decimal` over `Double` for all monetary values — floating point is not acceptable for money

### Access Control
- Default to `private` for implementation details; promote to `internal` only when needed
- Use case `execute()` methods are `public`-facing; internal helpers within a use case are `private`
- Repository protocol methods are `internal` (default); GRDB implementations keep internals `private`

### Line length
- Prefer lines **≤ 90 characters** — a soft limit; wrap or break expressions when it keeps code readable
- It is fine to exceed the limit for long string literals, URLs, or when breaking would harm clarity

---

## File Conventions

- One type per file. One use case per file. No exceptions.
- Filename matches the type name exactly — `CreateTransactionUseCase.swift` contains `CreateTransactionUseCase`
- Input/output structs for a use case are defined inside the use case file, not in separate files

```swift
// CreateTransactionUseCase.swift
struct CreateTransactionUseCase {

    struct Input { ... }   // defined here, not in a separate file
    struct Output { ... }  // same

    func execute(_ input: Input) throws -> Output { ... }
}
```

- Migrations are numbered sequentially and never modified after merging:
  `Migration_001_InitialSchema.swift`, `Migration_002_AddTags.swift`

---

## Error Handling

- All repository methods and use case `execute()` calls throw `AppError`
- `AppError` is the single error type across the codebase — never throw raw `Error` or custom per-domain errors
- Validate inputs at the top of `execute()` before any repository calls — fail fast with `AppError.validationFailed`
- Do not use `try?` to silently swallow errors — always propagate or handle explicitly
- Use `try?` only in UI layer when failure is genuinely non-critical and the fallback is clearly intentional

```swift
func execute(_ input: Input) throws -> Transaction {
    // 1. Validate first
    guard !input.merchant.isEmpty else {
        throw AppError.validationFailed("Merchant name cannot be empty")
    }
    guard input.amount != 0 else {
        throw AppError.validationFailed("Amount cannot be zero")
    }

    // 2. Then do work
    var transaction = Transaction(from: input)
    ...
}
```

---

## Use Case Conventions

- Every use case is a `struct` with a single `execute()` method
- Dependencies (repositories) are injected via `init` and stored as `let` constants
- No use case calls another use case — shared logic goes in `Helpers/`
- No use case imports GRDB — it only knows about repository protocols

```swift
struct CreateTransactionUseCase {

    private let transactions: TransactionRepositoryProtocol
    private let rules: RuleRepositoryProtocol
    private let accounts: AccountRepositoryProtocol

    init(
        transactions: TransactionRepositoryProtocol,
        rules: RuleRepositoryProtocol,
        accounts: AccountRepositoryProtocol
    ) {
        self.transactions = transactions
        self.rules = rules
        self.accounts = accounts
    }

    func execute(_ input: Input) throws -> Transaction { ... }
}
```

---

## Repository Conventions

- Repository protocols live in `Repositories/Protocols/` and contain zero GRDB imports
- GRDB implementations live in `Repositories/GRDB/` and conform to the protocol
- `save()` is upsert — insert if new, update if existing (keyed on `id`)
- `fetch(id:)` returns `Optional` — never throws `notFound` for a single fetch; callers decide if missing is an error
- `fetchAll()` returns an empty array if nothing exists — never throws for empty results
- Batch operations (e.g. `saveAll`) wrap in a single database transaction — all succeed or all fail
- `DatabaseQueue.write` returns the closure’s result; when it is not needed (e.g. `deleteAll` returns a row count), assign with `_ = try db.queue.write { ... }` so the compiler does not warn about an unused result

---

## Domain Model Conventions

- Domain models are plain `struct`s — no database annotations, no UI code, no business logic
- All models have an `id: UUID` and `createdAt: Date`
- Mutable fields use `var`; `id` and `createdAt` are `let`
- Domain models conform to `Equatable` and `Identifiable` at minimum
- GRDB-specific conformances (`FetchableRecord`, `PersistableRecord`) are added in the GRDB layer via extensions, not in the domain model itself — keeps domain models clean

```swift
// Domain/Transaction.swift — clean, no GRDB
struct Transaction: Equatable, Identifiable {
    let id: UUID
    var amount: Decimal
    var merchant: String
    ...
}

// Repositories/GRDB/GRDBTransactionRepository.swift — GRDB extension lives here
extension Transaction: FetchableRecord, PersistableRecord { ... }
```

---

## Testing Conventions

- Every use case has a corresponding test file in `Tests/UseCaseTests/{Domain}/`
- Use cases are tested with mock repositories — never a real database
- Mock repositories are simple `struct`s or `class`es conforming to the protocol, storing state in arrays
- Repository implementations are tested against a real in-memory GRDB database — not mocked
- Test method names follow `test_{useCase}_{scenario}_{expectedOutcome}`:
  `test_createTransaction_withNoMerchant_throwsValidationError`
- Each test is independent — no shared mutable state between tests

---

## Async & Concurrency

- Phase 0–1: everything is synchronous — `throws`, no `async`
- When async is introduced (Phase 3+): add `async` to repository protocols and use case `execute()` at that time
- Do not pre-emptively add `async` to things that don't need it yet
- Avoid `DispatchQueue` directly — prefer Swift concurrency (`async/await`) when the time comes

---

## Comments & Documentation

- Public-facing protocols and use cases get a single-line `///` doc comment describing what they do
- Implementation details do not need comments unless the logic is genuinely non-obvious
- Do not write comments that restate what the code already clearly says
- TODO comments are allowed but must include a phase reference: `// TODO(Phase 3): add CloudKit sync`

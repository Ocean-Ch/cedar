# Cedar — Claude Instructions

Cedar is a local-first personal finance app for macOS/iOS, built in Swift/SwiftUI with GRDB for local SQLite storage.

## Key docs

- `docs/architecture.md` — layering rules, hard rules, how to add things
- `docs/reference.md` — domain model concepts and service layer shape
- `docs/product.md` — product identity, visual language, UX principles

When docs conflict with source, source wins — fix the doc.

## Non-obvious rules

- `import GRDB` only in `Repositories/GRDB/` and `Database/` — nowhere else
- No use case calls another; extract shared logic to `Helpers/`
- `Decimal` for money and user-visible percentages; `Double` only for transient UI geometry
- Migrations are immutable once merged — add a new one, never edit an existing one
- Design tokens only (`AppColors`, `AppFonts`, `AppSpacing`, `AppRadius`) — no inline literals
- Do not add `async` preemptively; the codebase is sync today
- `@Observable` for ViewModels, not `ObservableObject`
- All errors are `AppError`

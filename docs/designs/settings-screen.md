# Settings Screen — Implementation Spec

> **Temporary spec.** Delete this file when the work is complete and merged.

## Architecture

### Theme system (full palette swap)

The current `Color.app*` extensions are static — switching palettes at runtime requires re-routing them through a mutable backing.

**Approach: backed-by-singleton + `.id` rebuild trigger.**

1. New `Cedar/UI/DesignSystem/Theme.swift` — `struct Theme { let id: String; let name: String; let primary, primaryContainer, surface, surfaceContainerLow, … Color }`. One struct per palette (3 cases).
2. New `Cedar/UI/DesignSystem/ThemeManager.swift` — `@Observable final class ThemeManager` holding `current: Theme`, persisting choice to `UserDefaults` under `cedar.theme`. Initialized eagerly in `CedarApp` before first render.
3. Refactor `AppColors.swift` — every `static let appPrimary = …` becomes `static var appPrimary: Color { Theme.current.primary }`, where `Theme.current` is a `nonisolated(unsafe) static var` mutated by `ThemeManager`. Main-actor-only mutation; safe in practice.
4. In `ContentView`, attach `.id(themeManager.current.id)` to the detail content so a theme change forces a clean rebuild. Inject `ThemeManager` via environment so the settings screen can drive it.

This keeps every existing `Color.appPrimary` call site untouched — zero churn outside `AppColors.swift` itself.

### Three curated themes

| ID | Name | Surface | Primary accent |
|---|---|---|---|
| `forest-floor` (default) | Forest Floor | Warm parchment `#fcf9f4` | Forest green `#173124` |
| `library-oak` | Library Oak | Creamier vellum `#f8f1e6` | Burnt amber `#7a4b1c` |
| `cobalt-vellum` | Cobalt Vellum | Cool off-white `#f5f5f1` | Slate cobalt `#1f3a5f` |

Each ships a full set of tokens (primary/secondary/tertiary/surface×7/on-surface/outline/warning/error). Derive secondary + container variants per theme to keep tonal hierarchy intact. Quick visual review in `#Preview` for each.

### Preferences (non-theme settings)

New `Cedar/Domain/Supporting/AppPreferences.swift` — `@Observable final class AppPreferences` with `displayCurrency: String`, `weekStartsOn: WeekStart`, `defaultBudgetPeriod: BudgetPeriod`, persisted via `UserDefaults` (one key per field). Single instance, lazy in `DependencyContainer`.

- **Display currency** — replace every hardcoded `"USD"` in ViewModels with `preferences.displayCurrency`. Inject `preferences` into each ViewModel via `init(container:)`. ~7 files (DashboardVM, TransactionsVM, AccountsVM, BudgetsVM, CategoriesVM, NewTransactionVM, NewBudgetVM). Hero number formatters re-derive on change because they read `preferences.displayCurrency` on each call and the VM is `@Observable`.
- **Week start** — surface a `weekStartsOn` enum (`.sunday`, `.monday`). Wire it into wherever weekly budget windows are computed (likely `RecurrenceCalculator` / `GetBudgetSummaryUseCase`). Audit shows budget weekly calcs use `Calendar.current` — thread the preference through.
- **Default budget period** — `NewBudgetViewModel.reset()` reads `preferences.defaultBudgetPeriod` instead of hardcoded `.monthly`.

## Settings screen

`Cedar/UI/Screens/Settings/SettingsView.swift` + `SettingsViewModel.swift`.

Layout (matches Categories/Budgets idiom — ScrollView, `appSurface` bg, `xl` padding):

```
Headline:  "Settings"  +  caption "Tune the app to your taste."

┌─ Appearance ──────────────────────────────────────┐
│  THEME                                             │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐         │
│  │ ⬤ ⬤ ⬤   │  │ ⬤ ⬤ ⬤   │  │ ⬤ ⬤ ⬤   │         │
│  │ Forest…  │  │ Library… │  │ Cobalt…  │         │
│  └──────────┘  └──────────┘  └──────────┘         │
└────────────────────────────────────────────────────┘

┌─ Display ─────────────────────────────────────────┐
│  Display currency      [ USD — Dollar  ▼ ]         │
│  Week starts on        ( Sunday | Monday )         │
│  Default budget period ( Weekly | Monthly )        │
└────────────────────────────────────────────────────┘

┌─ Data ────────────────────────────────────────────┐
│  ⤓ Export transactions (CSV)                       │
│  ⤒ Import transactions (CSV)                       │
│  ↻ Restore system categories                       │
│                                                    │
│  Reset all data   (destructive, far-right, plain)  │
└────────────────────────────────────────────────────┘

┌─ About ───────────────────────────────────────────┐
│  Cedar · v0.1 (build N) · the living ledger        │
└────────────────────────────────────────────────────┘
```

Cards: `appSurfaceContainerLowest` background, `AppRadius.xl`, `AppSpacing.lg` padding. Section eyebrows = `appLabelStyle`. Sub-section labels = `FormField` (reuse). No 1px borders (forbidden by design philosophy).

Theme swatches: one rounded square per theme showing three palette dots (primary / surface / on-surface). Active state = subtle ring in `appPrimary`. New atomic component `ThemeSwatch`.

Data buttons: `PillButton` `.secondary` for Export/Import/Restore. "Reset all data" = plain destructive text (matches FormSheet destructive vocabulary), behind a two-step confirmation alert.

## Wiring

- **`SidebarDestination`**: add `.settings = "settings"` case with `gear` icon. Promote the existing secondary `Settings` no-op into a real route. (Help stays a no-op for now.)
- **`ContentView`**: add `SettingsViewModel` and a `.settings` branch in `detailView`. Inject `themeManager` + `preferences` from container.
- **`DependencyContainer`**: add `lazy var preferences = AppPreferences()` and `lazy var themeManager = ThemeManager(preferences: preferences)`.
- **`CedarApp`**: instantiate `themeManager` after container; call `themeManager.applyPersistedTheme()` to seed `Theme.current` before the first view appears.

## Data ops detail

- Export: macOS `NSSavePanel` → call existing `ExportTransactionsUseCase` → write to chosen URL.
- Import: `NSOpenPanel` (file types: `public.comma-separated-values-text`) → read → `ImportTransactionsUseCase.execute(...)` → toast/alert with success count, reload everything.
- Restore: call `RestoreSystemCategoriesUseCase` (already wired), reload Categories VM.
- Reset all data: alert → second confirmation → close DB connection → delete sqlite file → message asking user to restart.

## Files touched

**New** (≈10 files):
- `Cedar/UI/DesignSystem/Theme.swift`
- `Cedar/UI/DesignSystem/ThemeManager.swift`
- `Cedar/UI/DesignSystem/Themes/ForestFloor.swift`
- `Cedar/UI/DesignSystem/Themes/LibraryOak.swift`
- `Cedar/UI/DesignSystem/Themes/CobaltVellum.swift`
- `Cedar/Domain/Supporting/AppPreferences.swift`
- `Cedar/Domain/Supporting/WeekStart.swift`
- `Cedar/UI/Components/Atomic/ThemeSwatch.swift`
- `Cedar/UI/Screens/Settings/SettingsView.swift`
- `Cedar/UI/Screens/Settings/SettingsViewModel.swift`

**Edited** (≈10 files):
- `AppColors.swift` (token → backed-by-Theme.current)
- `ContentView.swift` (route + VMs)
- `SidebarView.swift` (wire Settings)
- `CedarApp.swift` (seed theme)
- `DependencyContainer.swift` (preferences + themeManager)
- Currency `"USD"` sites in 7 ViewModels (Dashboard, Transactions, Accounts, Budgets, Categories, NewTransaction, NewBudget)
- `NewBudgetViewModel.swift` (default period)
- Budget week math site (week start)

## Verification

- Build (`make build` or xcodebuild).
- Launch app, walk through: switch each of the 3 themes → confirm dashboard, sidebar, modals all re-render; change currency → confirm dashboard hero re-formats; change default budget period → open New Budget, verify default; export → import round trip; restore categories.
- Confirm `Color.app*` call sites still compile without modification.

## Out of scope (deferred)

- Light/dark mode toggle (system-wide preferred color scheme).
- Per-account currency conversion to display currency (currently sum across accounts; multi-currency conversion is a Phase 1D task per docs).
- Help destination (still a no-op).

## Implementation order

1. Theme system (Theme, ThemeManager, three themes, AppColors refactor).
2. Settings screen scaffold + nav wiring + appearance section working.
3. AppPreferences + currency rewiring across ViewModels.
4. Week start + default budget period plumbing.
5. Data ops (export/import/restore/reset).
6. About section + polish.
7. Verify in running app, delete this spec file.

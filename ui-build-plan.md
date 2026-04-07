# Phase 1B — UI Build Plan

> This document is the ground truth for building the UI layer. It is written for Claude Code / Cursor — follow it step by step, in order. Do not skip steps or combine them. Each step has a clear deliverable and a definition of done.

---

## Context: What Already Exists

- **Backend is complete (Phase 1A).** All repositories, use cases, and domain models exist and work. The UI only needs to call Use Cases — never repositories directly.
- **Architecture rule:** `View → ViewModel → UseCase → Repository → Database`. ViewModels own the Use Cases. Views own nothing except their ViewModel and local UI state.
- **Design system source of truth:** `designs/pocket_slate/DESIGN.md` (philosophy), `designs/*/code.html` (exact token values — colors, radii, fonts), `designs/*/screen.png` (visual reference).
- **App name / brand:** "Pocket" — personal finance. Logo: `designs/cedar-logo.png`.

---

## Design System Reference

Before writing any UI code, internalize these key values extracted from `designs/dashboard/code.html`:

### Colors (hex → use as SwiftUI Color extensions)
| Token | Hex |
|---|---|
| `primary` | `#545f73` |
| `primary-dim` | `#485367` |
| `primary-container` | `#d8e3fb` |
| `on-primary` | `#f6f7ff` |
| `surface` | `#f7f9fb` |
| `surface-container-lowest` | `#ffffff` |
| `surface-container-low` | `#f0f4f7` |
| `surface-container` | `#e8eff3` |
| `surface-container-high` | `#e1e9ee` |
| `surface-dim` | `#cfdce3` |
| `on-surface` | `#2a3439` |
| `on-surface-variant` | `#566166` |
| `outline-variant` | `#a9b4b9` |
| `error` | `#9f403d` |
| `inverse-surface` | `#0b0f10` |

### Typography
| Role | Font | Size | Weight |
|---|---|---|---|
| Display | Manrope | 56pt / 3.5rem | SemiBold (600) |
| Headline | Manrope | 24pt / 1.5rem | Medium (500) |
| Title | Inter | 18pt / 1.125rem | SemiBold (600) |
| Body | Inter | 14pt / 0.875rem | Regular (400) |
| Label | Inter | 11pt / 0.6875rem | Bold (700), ALL CAPS, +0.05em tracking |

### Border Radius
| Token | Value |
|---|---|
| Default | 2pt |
| `lg` | 4pt |
| `xl` | 8pt |
| `full` | 12pt |

### Core Design Rules (enforce these across all files)
1. **No divider lines.** Use background color shifts to separate sections.
2. **No drop shadows on buttons.** Color shift on hover only.
3. **No pure black.** Use `on-surface` (#2a3439) for maximum darkness.
4. **No 1px borders for layout.** Borders are only for accessibility ghost hints at 15% opacity.
5. **Primary CTA gradient:** linear, 15°, from `primary` (#545f73) to `primary-container` (#d8e3fb).
6. **Floating menus:** 64px blur, `on-surface` at 4% opacity ambient shadow.
7. **Glassmorphic overlays:** `surface-container-lowest` at 80% opacity + 20px backdrop blur.

---

## UI Folder Structure

Before writing any code, create the following folder structure under `BudgetApp/UI/`:

```
BudgetApp/UI/
├── DesignSystem/
│   ├── AppColors.swift
│   ├── AppFonts.swift
│   └── AppSpacing.swift
├── Components/
│   ├── Atomic/
│   │   ├── AppButton.swift
│   │   ├── AppTextField.swift
│   │   ├── SidebarNavItem.swift
│   │   ├── StatCard.swift
│   │   ├── TagChip.swift
│   │   ├── FilterPill.swift
│   │   └── SectionHeader.swift
│   └── Composite/
│       ├── TransactionRow.swift
│       ├── AccountCard.swift
│       ├── CategoryCard.swift
│       ├── BudgetProgressBar.swift
│       └── SpendingChart.swift
├── Screens/
│   ├── Dashboard/
│   │   ├── DashboardView.swift
│   │   └── DashboardViewModel.swift
│   ├── Accounts/
│   │   ├── AccountsView.swift
│   │   └── AccountsViewModel.swift
│   ├── Transactions/
│   │   ├── TransactionsView.swift
│   │   └── TransactionsViewModel.swift
│   ├── Categories/
│   │   ├── CategoriesView.swift
│   │   └── CategoriesViewModel.swift
│   └── NewTransaction/
│       ├── NewTransactionView.swift
│       └── NewTransactionViewModel.swift
└── Shell/
    ├── ContentView.swift
    └── SidebarView.swift
```

---

## Step 1B-i — Design System & App Shell

**Goal:** Every subsequent step imports from this file. Get it right first.

### Task 1: AppColors.swift
- Define a `Color` extension with a static property for every token in the table above.
- Example pattern: `static let primary = Color(hex: "#545f73")`
- Include a `Color(hex:)` initializer if one doesn't exist in the project yet.
- Do NOT use system colors like `.blue` or `.gray` anywhere in the UI layer.

### Task 2: AppFonts.swift
- Define a `Font` extension with static properties for each typography level.
- Custom fonts (Manrope, Inter) must be added to the Xcode project and registered in `Info.plist`. If not yet added, do that first — download from Google Fonts.
- Fallback: if custom fonts fail, use `.system` with matching weights until they're registered.
- Example: `static var headline: Font { Font.custom("Manrope", size: 24).weight(.medium) }`

### Task 3: AppSpacing.swift
- Define a `CGFloat`-based spacing scale as a `struct AppSpacing` with static constants.
- Values: `xs = 4`, `sm = 8`, `md = 16`, `lg = 24`, `xl = 32`, `xxl = 48`.

### Task 4: ContentView.swift + SidebarView.swift (App Shell)
- `ContentView` should be a `NavigationSplitView` with a sidebar column and a detail column.
- Sidebar width: ~220pt. Background: `Color.surfaceContainerLow`.
- Sidebar items (in order): Dashboard, Accounts, Transactions, Categories. Separator. Settings, Help.
- Each sidebar item is a `SidebarNavItem` component (to be built in Step 2, stub it for now).
- The selected item drives the content area. Use an enum `SidebarDestination` to model selection.
- At the top of the sidebar: the "Pocket" logo + "Personal Finance" subtitle.
- At the bottom of the sidebar: user avatar + name (hardcode a placeholder for now).
- Visual reference: left column of `designs/dashboard/screen.png`.

**Definition of done for 1B-i:** The app launches showing a two-column layout. Sidebar has labeled items. Content area is empty/placeholder. No crashes.

---

## Step 1B-ii — Atomic Components

Build each component below in its own file. Every component **must** include an Xcode `#Preview` block so you can verify it visually before wiring it to any screen. Do not move to the next component until the current one previews correctly.

### AppButton
- **Primary variant:** Filled with `Color.primary`. Text: `Color.onPrimary`. Radius: `AppRadius.xl` (8pt). On hover: `Color.primaryDim`. No shadow.
- **Secondary variant:** No fill. Border: `Color.outlineVariant` at 20% opacity. Text: `Color.onSurface`. Same radius.
- **Gradient variant (for main CTAs):** Linear gradient 15°, from `Color.primary` to `Color.primaryContainer`.
- Accepts a `label: String` and `action: () -> Void`. Optional `isDestructive` flag uses `Color.error`.

### AppTextField
- No background fill. Bottom border only: `Color.outlineVariant` at 30% opacity, 1pt.
- On focus: bottom border transitions to `Color.primary`, 1.5pt.
- Vertical padding: 16pt. No horizontal padding (aligns to editorial grid).
- Accepts a `placeholder: String` and a `Binding<String>`.

### SidebarNavItem
- Displays an SF Symbol icon + label text side by side.
- Inactive: icon and label in `Color.onSurfaceVariant`.
- Active/selected: background `Color.surfaceContainerHigh`, icon and label in `Color.onSurface`. Left edge accent: 2pt bar in `Color.primary`.
- Radius: `AppRadius.lg` (4pt).

### StatCard
- Used on the Transactions screen for the 4 summary stats at the top.
- Displays: a label (uppercase, `AppFonts.label`), a value (large, `AppFonts.title`), and an optional delta badge.
- Background: `Color.surfaceContainerLowest`. Radius: `AppRadius.xl`.
- No border. No shadow.

### TagChip
- Small pill showing a tag name.
- Background: `Color.surfaceContainerHigh`. Text: `Color.onSurfaceVariant`, `AppFonts.label`.
- Radius: `AppRadius.full` (12pt).
- Optional `onRemove` closure — shows an "×" button if provided.

### FilterPill
- Used above the transaction list for date range, category, and tag filters.
- Inactive: ghost style (outline at 20% opacity).
- Active: filled with `Color.surfaceContainerHigh`.
- Shows a small disclosure chevron. Tappable.

### SectionHeader
- A two-element row: left title (`AppFonts.label`, ALL CAPS, `Color.onSurfaceVariant`) + optional right action link.
- Bottom padding of `AppSpacing.sm`. No border below it — the section content handles separation via background shift.

**Definition of done for 1B-ii:** Every component has a working preview in Xcode. No component references hardcoded colors or fonts.

---

## Step 1B-iii — Composite Components

Build each below. Each composite uses only the Atomic components from Step 2. Each must have a `#Preview`.

### TransactionRow
Visual reference: `designs/transactions/screen.png` (the list rows), `designs/dashboard/screen.png` (Recent Transactions section).

- Displays: merchant icon/initial avatar, merchant name, category badge, tags (as `TagChip`s), date, and amount.
- Amount: green for income (`+`), `Color.onSurface` for expenses (`-`).
- Background: `Color.surfaceContainerLowest`. No divider below — use `AppSpacing.sm` vertical gap between rows.
- Accepts a `Transaction` domain model.

### AccountCard
Visual reference: `designs/accounts/screen.png` (the card grid at top).

- Displays: account type label, bank name, last-4 (for credit/chequing), balance, and a small status badge.
- Background: `Color.surfaceContainerLowest`. Radius: `AppRadius.xl`.
- The "Add New Account" card variant: dashed border `Color.outlineVariant` at 30%, center-aligned `+` icon.
- Accepts an `Account` domain model (or nil for the add-new variant).

### CategoryCard
Visual reference: `designs/categories/screen.png` (Active Allocations section).

- Displays: category name, icon, budget amount, spent amount, and a `BudgetProgressBar`.
- Subtitle shows "X% used" in `AppFonts.label`.
- Background: `Color.surfaceContainerLowest`. Radius: `AppRadius.xl`.
- Accepts a `Category` plus a budget/spend summary value object.

### BudgetProgressBar
- A segmented bar showing percentage spent of budget.
- Under 80%: fill `Color.primary`.
- 80–99%: fill amber/warning (define a `warning` color: `#b5832a`).
- 100%+: fill `Color.error`.
- Height: 4pt. Radius: `AppRadius.full`. Background track: `Color.surfaceContainerHigh`.
- Accepts `spent: Double` and `total: Double`.

### SpendingChart
Visual reference: `designs/dashboard/screen.png` (Spending Trajectory chart).

- A line chart using **Swift Charts** (import Charts).
- Shows current period and previous period as two separate lines.
- Current: `Color.primary`. Previous: `Color.outlineVariant`.
- No Y-axis labels. Minimal X-axis labels (just dates). No grid lines — background provides the grid feel.
- Accepts `[SpendingDataPoint]` where `SpendingDataPoint` is a simple struct with `date: Date` and `amount: Double`.

**Definition of done for 1B-iii:** All composites preview in Xcode with hardcoded mock data. No screen code yet.

---

## Step 1B-iv — Screens + ViewModels

Build one screen at a time. The pattern is always the same:

1. Create `XxxViewModel.swift` — `@Observable` class, owns the relevant Use Cases, exposes `@Published`-equivalent state.
2. Create `XxxView.swift` — uses `@State var viewModel = XxxViewModel()` (or injected). Layout uses only components from Steps 2 and 3.
3. Add a `#Preview` with mock data.
4. Do not wire to the real shell until all screens are done.

### Screen order (build in this sequence):

#### 1. DashboardView
Visual reference: `designs/dashboard/screen.png`.

Layout (right column, top to bottom):
- Page header: "PORTFOLIO" label + "Net Worth" headline + total balance + delta badge.
- Two-column row: Spending Trajectory chart (left, ~60% width) + Budget Health list (right, ~40% width).
  - Budget Health: list of categories, each showing a label + `BudgetProgressBar` + percentage.
- Two-column row: Recent Transactions (`TransactionRow` list, ~60%) + Top Spending Categories (right, ~40%).
  - Recent Transactions has a "VIEW LEDGER" link that navigates to TransactionsView.
- Bottom left corner (sidebar footer area): "Portfolio Growth" stat with delta.

ViewModel connects to: `GetNetWorthUseCase` (or equivalent), `GetRecentTransactionsUseCase`, `GetBudgetSummaryUseCase`, `GetTopCategoriesUseCase`.

#### 2. AccountsView
Visual reference: `designs/accounts/screen.png`.

Layout:
- Page header: "PORTFOLIO OVERVIEW" label + total balance headline + filter buttons (USD TOTAL, delta).
- Account card grid: 3 columns, `AccountCard` for each account + one add-new card.
- Recent Activity section: `SectionHeader` + filterable `TransactionRow` list + Financial Insight panel (right sidebar panel).
- Financial Insight panel: a `surface-container-high` panel with a short AI-style insight text and a savings rate stat. (Hardcode placeholder text for now — this gets real data in Phase 5.)

ViewModel connects to: `GetAccountsUseCase`, `GetRecentTransactionsUseCase`.

#### 3. TransactionsView
Visual reference: `designs/transactions/screen.png`.

Layout:
- Page header: "WORKSPACE / FINANCIAL LOG" breadcrumb + "Transactions" headline.
- Stats row: 4 `StatCard`s — Net Cashflow, Total Deposits, Total Balance, Budget Health %.
- Filter row: date range `FilterPill`, category `FilterPill`, tags `FilterPill`, Export CSV button, Filters button.
- Sortable column-header row: Date, Payee, Category, Tags, Amount.
- Transaction list: `TransactionRow` for each, grouped or flat (start flat).
- Pagination footer: "Showing X–Y of Z transactions" with previous/next.
- Bottom toolbar: tab bar icons for list / chart / trend / export views (stub the non-list tabs for now).

ViewModel connects to: `GetTransactionsUseCase` (with filter/sort/pagination parameters), `GetTransactionSummaryUseCase`.

#### 4. CategoriesView
Visual reference: `designs/categories/screen.png`.

Layout:
- Page header: "Categories" headline + subtitle.
- Two-column hero section: Monthly Spending Trends bar chart (left, ~60%) + "Tailor Your Pocket" panel (right, ~40%). The right panel has descriptive text + "Edit Bill" and "Create Category" buttons.
- Active Allocations: `SectionHeader` + 3-column grid of `CategoryCard`s.
- Workspace Insight: full-width panel with AI-style summary text. (Hardcode placeholder — Phase 5.)
- Footer: tiny legal/attribution line (can omit for now).

ViewModel connects to: `GetCategoriesUseCase`, `GetBudgetSummaryUseCase`, `GetSpendingByPeriodUseCase`.

#### 5. NewTransactionView
Visual reference: `designs/new_transaction/screen.png`.

This is a modal sheet (not a full NavigationSplitView column). It slides up over the current screen.

Layout:
- Breadcrumb: "TRANSACTIONS / NEW ENTRY"
- Headline: "New Transaction" + subtitle.
- Amount input: large display-size `AppTextField` prefixed with "$". Center-aligned.
- Form grid (2 columns below amount):
  - Date picker (left)
  - Account dropdown (right)
  - Merchant/payee field (left) — "Where did you spend?"
  - Category dropdown (right)
- Tags section: existing tags shown as `TagChip`s + "Add tag..." input.
- Receipt Attachment: upload zone with drag-and-drop hint, camera/upload/photo icons.
- Bottom action bar: Quick Add, Approval, Upload, Reports tab icons.

ViewModel connects to: `CreateTransactionUseCase`, `GetAccountsUseCase`, `GetCategoriesUseCase`, `GetTagsUseCase`.

**Definition of done for 1B-iv:** All 5 screens preview in Xcode with mock data. ViewModels compile and connect to use cases. No navigation wired yet.

---

## Step 1B-v — Navigation & Wiring

**Goal:** Make everything work together.

### Task 1: Wire SidebarDestination to screens
- `ContentView` switches the detail pane based on `SidebarDestination` selection.
- Each case maps to its screen: `.dashboard → DashboardView()`, `.accounts → AccountsView()`, etc.
- The sidebar highlights the active item via `SidebarNavItem`'s selected state.

### Task 2: Wire the "New Transaction" button
- The `+ New Transaction` button in the top-right toolbar (visible on all screens) triggers a `.sheet` presenting `NewTransactionView`.
- On successful submission, the sheet dismisses and the active screen refreshes.

### Task 3: "VIEW LEDGER" deep link
- The Recent Transactions section on Dashboard has a "VIEW LEDGER" link.
- Tapping it should set `SidebarDestination` to `.transactions`.

### Task 4: Real data pass-through check
- At this point, do a single end-to-end sanity check: create a transaction via `NewTransactionView`, then confirm it appears in `TransactionsView` and is reflected in `DashboardView`'s net worth and recent transactions. Fix any data-flow gaps.

**Definition of done for 1B-v:** App launches, you can tap through all 5 screens via the sidebar, open and submit the New Transaction modal, and see the data reflected live. Phase 1B is complete.

---

## Notes for Claude Code

- **Read the designs before writing each screen.** Always open `designs/<screen>/screen.png` and `designs/<screen>/code.html` before generating code for that screen.
- **Never write a color as a hex literal in a View file.** Always use `Color.<token>` from `AppColors.swift`.
- **Never write a font size as a raw number in a View file.** Always use `Font.appHeadline` etc. from `AppFonts.swift`.
- **Use `@Observable` (iOS 17+ / macOS 14+).** Do not use the old `ObservableObject` + `@Published` pattern unless you have a reason.
- **One file per component or screen.** No mega-files.
- **Xcode Previews are mandatory** for every component and screen. They are the fastest feedback loop — use them.
- **Ask before inventing.** If a screen requires data that doesn't seem to be covered by any existing Use Case, stop and flag it rather than making up a new repository call.

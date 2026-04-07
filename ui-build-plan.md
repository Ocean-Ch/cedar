# Phase 1B — UI Build Plan

> This document describes **what to build and in what order**. It does not describe how things should look — all visual decisions live in `designs/design-philosophy.md`. Read that document first, then return here.

---

## Before You Start

**Always read these files before touching any screen:**
1. `designs/design-philosophy.md` — color tokens, typography rules, component rules
2. `designs/<screen>/screen.png` — visual reference for the screen you're building
3. `designs/dashboard/code.html` — exact token hex values and HTML layout patterns

**Architecture rule:** `View → ViewModel → UseCase → Repository → Database`. ViewModels own Use Cases. Views own nothing except their ViewModel and local UI state. Never call a repository directly from a View or ViewModel.

**The backend (Phase 1A) is complete.** All repositories and use cases exist and work. Ask before inventing new data calls — if a screen needs data that doesn't seem covered by any existing Use Case, stop and flag it.

### Consistency Rule — Screens Are Content Only

The sidebar, top toolbar, and "New Transaction" button live in **`ContentView.swift` and `SidebarView.swift` only**. Individual screen Views (DashboardView, AccountsView, etc.) contain **only their content area** — they have no knowledge of navigation chrome. This is how consistency is enforced structurally: there is one sidebar, one toolbar, and they cannot diverge across screens.

Concretely: if you are implementing `AccountsView` and feel the urge to add a sidebar or a top bar inside that file, stop — you are in the wrong place. The shell handles it.

The Stitch-generated screen images show the full app frame (sidebar + content) for reference. When implementing an individual screen View, only implement what lives to the right of the sidebar. The shell wraps it.

Visual inconsistencies between the Stitch screens (slightly different spacing, font rendering, card shades) are irrelevant. The implementation is driven by `AppColors`, `AppFonts`, and `AppSpacing` — not by pixel-matching the images. If a token says `Color.surfaceContainerLowest`, every card using that token is identical by definition.

---

## UI Folder Structure

Create the following structure under `BudgetApp/UI/` before writing any component or screen code:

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
│       ├── TreeRingChart.swift
│       └── SpendingBarChart.swift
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

### Task 1: AppColors.swift
- Define a `Color` extension with a static property for every token in `designs/design-philosophy.md §2`.
- Use a `Color(hex:)` initializer (add one to the project if it doesn't exist).
- No hardcoded hex values anywhere else in the codebase — all color references go through this file.

### Task 2: AppFonts.swift
- Define a `Font` extension with static properties for each typography level in `designs/design-philosophy.md §3`.
- **Custom fonts required:** Cormorant Garamond (serif) and Inter (sans-serif). Download from Google Fonts, add to the Xcode project, and register in `Info.plist` before writing any font code.
- Fallback: if font registration fails during setup, use `.system` with matching weights as a temporary stand-in.
- Example pattern: `static var displayLg: Font { Font.custom("Cormorant Garamond", size: 56).weight(.light) }`

### Task 3: AppSpacing.swift
- Define a `struct AppSpacing` with static `CGFloat` constants: `xs = 4`, `sm = 8`, `md = 16`, `lg = 24`, `xl = 32`, `xxl = 48`.

### Task 4: ContentView.swift + SidebarView.swift
- `ContentView` is a `NavigationSplitView` with a sidebar column (~220pt) and a detail column.
- Sidebar background: `Color.surfaceContainerLow`. No border — background shift separates it from content.
- `SidebarDestination` enum drives the content column. Cases: `.dashboard`, `.accounts`, `.transactions`, `.categories`.
- Sidebar items (top group): Dashboard, Accounts, Transactions, Categories. Separator. Settings, Help.
- Active item: right-edge 2px `Color.primary` bar, no background fill. Inactive: `Color.onSurfaceVariant` at 70% opacity.
- Sidebar header: "Cedar" in `AppFonts.headlineSm`, "THE LIVING LEDGER" as `AppFonts.label` (uppercase, tracked).
- Sidebar footer: user avatar circle + name + role subtitle. Hardcode placeholder for now.
- Each sidebar item is a `SidebarNavItem` component (stubbed until Step 2).

**Definition of done:** App launches showing a two-column layout. Sidebar renders with labeled items. Content area shows a placeholder. No crashes.

---

## Step 1B-ii — Atomic Components

Build each component in its own file with an Xcode `#Preview`. Do not move to the next component until the current one previews correctly. No component may contain hardcoded colors, fonts, or spacing values — everything goes through `AppColors`, `AppFonts`, `AppSpacing`.

### AppButton
Three variants (use an enum parameter):
- **Primary:** Gradient fill per `designs/design-philosophy.md §5`. Text: `Color.onPrimary`. Radius: `AppRadius.lg`.
- **Secondary:** No fill, `Color.onSurface` text, `Color.primary` icon. Ghost style.
- **Tertiary:** `Color.surfaceContainerHigh` fill, `Color.onSurface` text.
Accepts `label: String`, `variant: ButtonVariant`, `action: () -> Void`. Optional `isDestructive` flag uses `Color.error`.

### AppTextField
- No background fill. Bottom-only border: `Color.outlineVariant`, 1pt.
- On focus: border transitions to `Color.primary`, 2pt.
- Vertical padding: `AppSpacing.md`. No horizontal padding.
- Accepts `placeholder: String`, `Binding<String>`.

### SidebarNavItem
- Icon (SF Symbol, thin weight) + uppercase label, side by side.
- Inactive: `Color.onSurfaceVariant` at 70% opacity.
- Active: right-edge 2pt bar in `Color.primary`. Icon and label in `Color.onSurface` at full opacity.
- Accepts `icon: String` (SF Symbol name), `label: String`, `isActive: Bool`.

### StatCard
- Used on Transactions screen — summary stats at top.
- Shows: uppercase label (`AppFonts.label`), a large value (`AppFonts.title`), optional delta badge.
- Two visual variants: light (`Color.surfaceContainerLowest` background) and dark (`Color.primary` background, `Color.onPrimary` text).
- Radius: `AppRadius.xl`. No border, no shadow.

### TagChip
- Small pill. Background: `Color.surfaceContainerHigh`. Text: `Color.onSurfaceVariant`, `AppFonts.label`.
- Radius: `AppRadius.full`.
- Optional `onRemove: (() -> Void)?` — shows "×" if provided.

### FilterPill
- Date/category/tag filter controls above the transaction list.
- Inactive: ghost style, `Color.outlineVariant` border at 20% opacity.
- Active: `Color.surfaceContainerHigh` fill.
- Trailing disclosure chevron. Tappable.

### SectionHeader
- Left: title string as `AppFonts.label` (uppercase, `Color.onSurfaceVariant`).
- Right: optional action label string with a tap handler.
- No border below — section content handles visual separation via background.

**Definition of done:** Every atomic component previews correctly in Xcode with mock inputs.

---

## Step 1B-iii — Composite Components

Each composite uses only Atomic components from Step 2 and data from Domain models. Each must have a `#Preview` with hardcoded mock data.

### TransactionRow
Visual reference: `designs/transactions/screen.png`, `designs/dashboard/screen.png`.
- Displays: small category icon badge (circle, colored), description/payee name, category label + account label on second line, date, amount.
- Amount: `Color.primary` for income, `Color.onSurface` for expenses.
- No divider below — rows are separated by `AppSpacing.sm` vertical gap.
- Accepts a `Transaction` domain model.

### AccountCard
Visual reference: `designs/accounts/screen.png`.
- Type tag (DAILY / GROWTH / MARKET) top-right in `AppFonts.label`.
- Balance in `AppFonts.headlineSm` (serif).
- Progress bar below balance showing % of monthly budget used.
- Add-new variant: dashed `Color.outlineVariant` border at 30%, centered `+`, no balance content.
- Accepts `Account?` (nil = add-new variant).

### CategoryCard
Visual reference: `designs/categories/screen.png` (Allocation Ledger section).
- Shows: category icon, name, budget amount, spent amount, a `BudgetProgressBar`, "X% utilized / $Y left" footer line.
- Overspent state: bar in `Color.secondary`, "OVERSPENT" badge in `Color.secondaryContainer`.
- Radius: `AppRadius.xl`. Background: `Color.surfaceContainerLowest`.
- Accepts a `Category` plus a spend summary value struct.

### BudgetProgressBar
- Thin bar (4pt height) showing spent/total ratio.
- Under 80%: `Color.primary` fill.
- 80–99%: a warning amber (define `Color.warning = Color(hex: "#a07820")`).
- 100%+: `Color.secondary` fill (terracotta overspend signal).
- Track background: `Color.surfaceContainerHigh`.
- Radius: `AppRadius.full`.
- Accepts `spent: Double`, `total: Double`.

### TreeRingChart
Visual reference: `designs/dashboard/screen.png` (Budget Health), `designs/categories/screen.png` (hero chart).

This is the signature component. Implementation approach:
- Use SwiftUI `Canvas` or a `ZStack` of `Circle().trim(from:to:).stroke(style: StrokeStyle(lineWidth: X, lineCap: .round))` views.
- Each ring represents one category. Rings are concentric — outermost is the first category.
- Ring colors cycle through `Color.primary`, `Color.secondary`, `Color.tertiary`, then their containers.
- Center: total aggregate value in `AppFonts.displayLg` (Cormorant Garamond, weight 300).
- Optional: apply the tree-ring radial gradient texture as a background behind the rings (from `designs/dashboard/code.html` `.tree-ring` CSS pattern).
- Accepts `[TreeRingSlice]` where `TreeRingSlice` is `{ label: String, value: Double, color: Color }`.

### SpendingBarChart
Visual reference: `designs/dashboard/screen.png` (Spending Trajectory).
- A bar chart using **Swift Charts** (`import Charts`).
- Two bar series: Current Period (`Color.primary`) and Projected (`Color.surfaceContainerHigh`).
- No Y-axis labels. Minimal X-axis: month abbreviations only.
- No grid lines — background provides depth.
- Subtle tree-ring radial texture behind the chart area (same pattern as TreeRingChart background).
- Accepts `[SpendingDataPoint]` where `SpendingDataPoint` is `{ date: Date, amount: Double, isProjected: Bool }`.

**Definition of done:** All composites preview in Xcode with mock data. No screen code yet.

---

## Step 1B-iv — Screens + ViewModels

Build one screen at a time. Pattern:

1. Create `XxxViewModel.swift` — `@Observable` class (use the iOS 17+ `@Observable` macro, not the old `ObservableObject` + `@Published` pattern). Owns the relevant Use Cases. Exposes state the View binds to.
2. Create `XxxView.swift` — uses `@State var viewModel = XxxViewModel()` (or injected). Layout uses only components from Steps 2 and 3.
3. Add a `#Preview` with mock data or a mock ViewModel.
4. Do not wire into the navigation shell until all screens are done (Step 5).

### Build order:

#### 1. DashboardView + DashboardViewModel
Visual reference: `designs/dashboard/screen.png`.

Layout (content column, top to bottom):
- "AGGREGATE VALUE" label + Display-weight balance + delta pill.
- Descriptive body text below the balance (one or two lines).
- Two-column row (~60/40 split):
  - Left: `SpendingBarChart` inside a `surface-container-lowest` card with "Spending Trajectory" serif title, "MONTHLY FLOW OBSERVATION" label, QUARTERLY VIEW / FILTER ASSETS / REPORT tab bar at bottom.
  - Right: `TreeRingChart` inside a card with "Budget Health" serif title, "RESOURCE ALLOCATION" label, then a list of category rows (label + percentage).
- "Recent Activity" section: `SectionHeader` ("THE DAILY LEDGER ENTRIES" subtitle) + "EXPORT CSV" link + `TransactionRow` list.

ViewModel connects to: aggregate net worth, recent transactions (last 5), budget category summary (for TreeRingChart), spending by month (for SpendingBarChart).

#### 2. AccountsView + AccountsViewModel
Visual reference: `designs/accounts/screen.png`.

Layout:
- Date label at top (e.g., "October 24, 2023") — use current date.
- "TOTAL NET WORTH" label + Display-weight balance + delta pill.
- Editorial quote below balance — italic serif. Hardcode: *"Wealth is the ability to fully experience life." — Henry David Thoreau*.
- Three-column account card row (`AccountCard` × 3) + no add-new card here (add-new goes in a separate flow later).
- "Recent Movement" section: `SectionHeader` + `TransactionRow` list (richer metadata than Dashboard — show account name and relative timestamp).
- "The Sapling Report" panel (right side, ~30% width): dark `Color.primaryContainer` background, `AppFonts.headlineSm` serif title, Inter body insight text, "REFINE STRATEGY" tertiary button. Hardcode placeholder text for Phase 1B.
- Below Sapling Report: "ASSET ALLOCATION" section with three items (Equities, Fixed Income, Liquidity) each with a `BudgetProgressBar`. Liquidity bar uses `Color.secondary` to suggest caution.

ViewModel connects to: all accounts (for cards + net worth), recent transactions (for Recent Movement list), asset allocation percentages.

#### 3. TransactionsView + TransactionsViewModel
Visual reference: `designs/transactions/screen.png`.

Layout:
- "Transactions" in `AppFonts.headline` serif.
- Top row: two dark `StatCard`s (Net Outflow, Total Deposits) on the left + "EXPORT CSV" and "Generate PDF Report" buttons clustered on the right.
- Filter row: date `FilterPill`, category `FilterPill`, tags `FilterPill`. Right side: "SHOWING X TRANSACTIONS" label.
- Table with column headers: DATE, DESCRIPTION, CATEGORY, AMOUNT. Sortable headers (add a sort indicator chevron, but full sort is stretch — start with default order).
- `TransactionRow` list. Rows are separated by `AppSpacing.sm`, no dividers.
- "LOAD MORE ENTRIES" ghost `AppButton` centered at the bottom (loads next page). Show entry count below it ("Showing X of Y").

ViewModel connects to: `GetTransactionsUseCase` with filter/sort/pagination parameters. `GetTransactionSummaryUseCase` for the stat cards.

#### 4. CategoriesView + CategoriesViewModel
Visual reference: `designs/categories/screen.png`.

Layout:
- "Monthly Growth" in `AppFonts.headline` serif (not "Categories").
- Hero two-column section (~40/60 split):
  - Left: large `TreeRingChart` with total spend in the core.
  - Right: editorial copy — *"Your financial forest is deepening."* (body text uses italic serif for emphasis word). Health Score + Growth Index stats below.
- "Allocation Ledger" section: `SectionHeader` + "Manage Budget →" action link + grid of `CategoryCard`s (3 columns). Last card is the add-new variant (dashed border, `+`).
- "Growth Archetype" panel: full-width dark card (`Color.primaryContainer` background). "GROWTH ARCHETYPE" label. "You are a" in body text + "Steady Oak." in Display italic serif. Descriptive paragraph below. Hardcode all text for Phase 1B.

ViewModel connects to: all categories, current period budget/spend summary per category, tree ring data.

#### 5. NewTransactionView + NewTransactionViewModel
Visual reference: `designs/new_transaction/screen.png`.

This is a modal sheet (`.sheet` modifier), not a full column. Presented over the current screen.

Layout:
- "Record Entry" in `AppFonts.headline` serif top-left.
- "Save Transaction" primary `AppButton` top-right.
- Decorative quote top-right (italic serif, smaller than the heading). Hardcode: *"Wealth consists not in having great possessions, but in having few wants." — Epictetus*.
- "TRANSACTION AMOUNT" label + large Display `AppTextField` prefixed with "$". Bottom-border-only input.
- Two-column form grid:
  - Row 1: Date of Record (native `DatePicker`) | Source Account (dropdown `Menu`).
  - Row 2: Payee / Entity (`AppTextField`, placeholder "e.g. Hudson Coffee Roasters") | Category (dropdown `Menu` with icon).
- Identifiers (Tags): existing `TagChip`s + `AppTextField` for adding new tags (pressing Enter adds a chip).
- Reflections / Memo: `AppTextField` (multiline `TextEditor`), placeholder "Add a personal note about this allocation..."
- Digital Proof (Receipt): right-side panel with dashed `Color.outlineVariant` border (30% opacity). "Archive Receipt" label + file icon + "Drag and drop scan or click to browse local files" hint. Tapping opens file picker. Radius: `AppRadius.xl`.

ViewModel connects to: `CreateTransactionUseCase`, `GetAccountsUseCase`, `GetCategoriesUseCase`, `GetTagsUseCase`.

**Definition of done for 1B-iv:** All 5 screens preview in Xcode with mock data. ViewModels compile and call real Use Cases without crashing.

---

## Step 1B-v — Navigation & Wiring

### Task 1: Wire SidebarDestination to screens
- `ContentView` switches the detail column based on the selected `SidebarDestination`.
- Each case maps to its view: `.dashboard → DashboardView()`, `.accounts → AccountsView()`, etc.
- Sidebar highlights the active `SidebarNavItem`.

### Task 2: Wire the "+ New Transaction" button
- A persistent "+ New Transaction" primary `AppButton` appears in the top-right toolbar on all screens (add it to `ContentView`'s toolbar).
- Tapping it presents `NewTransactionView` as a `.sheet`.
- On successful submission, the sheet dismisses. The active screen should refresh automatically if the ViewModel observes the data source (verify this works end-to-end).

### Task 3: "VIEW ALL STATEMENT" / "EXPORT CSV" deep links
- "VIEW ALL STATEMENT" on the Accounts screen sets `SidebarDestination` to `.transactions`.
- Pass any pre-set filters (e.g., selected account) via the ViewModel or a shared navigation state object.

### Task 4: End-to-end smoke test
Create a transaction via `NewTransactionView`, then confirm:
1. It appears in `TransactionsView`.
2. It appears in `DashboardView`'s Recent Activity.
3. The net worth and stat cards update to reflect it.

Fix any data-flow gaps before marking Phase 1B complete.

**Definition of done for 1B-v:** App launches, all 5 screens are reachable via the sidebar, the New Transaction modal opens and submits successfully, and data updates propagate to all screens. Phase 1B is complete.

---

## General Rules for Claude Code

- **Read the design files before writing each screen.** Always open `designs/<screen>/screen.png` before generating code for that screen.
- **No hardcoded colors.** Use `Color.<token>` from `AppColors.swift` exclusively.
- **No hardcoded font sizes.** Use `Font.app<Level>` from `AppFonts.swift` exclusively.
- **Use `@Observable` (macOS 14+).** Do not use `ObservableObject` + `@Published` unless there is a specific reason.
- **One file per component or screen.** No mega-files.
- **Xcode Previews are mandatory** for every component and screen. They are the fastest feedback loop.
- **Ask before inventing.** If a screen seems to need data not covered by existing Use Cases, stop and flag it rather than calling repositories directly.

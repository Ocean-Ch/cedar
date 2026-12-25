# Cedar — Product

> This is the north star. Every product, visual, and copy decision must answer to it. The four docs in `docs/` describe principles; the code in `Cedar/` describes today's implementation. When you need the current shape of a thing, read the source.

---

## What Cedar is

Cedar is a personal-finance app for people who want to take their money seriously without feeling like they're operating a spreadsheet. The app is local-first, offline-capable, and built to be driven by a person — and, later, by AI agents through the same service layer the UI uses.

It is not a budgeting tracker. It is a quiet, premium surface where the user grows a financial record over time, the way one tends a garden.

---

## The standing preface

Any change — a new screen, a new component, a copy tweak, a refactor — is measured against three properties. If a change weakens any of them, it does not ship.

1. **Premium and elegant.** Editorial restraint, generous whitespace, intentional asymmetry. The app should feel closer to a fine journal than to a SaaS dashboard. Forest-floor palette, serif for wealth aggregates, sans for transactional data.
2. **Earthy — the cultivation metaphor.** The user is growing something. The visual language borrows from botanical journals and ledger books. Money in / money out should feel like seasons of a garden, not transactions in a database. The metaphor is *felt*, not stated — we do not write "your money tree" on a screen.
3. **Low cognitive load.** Every screen should be readable in a glance. Every action should be obvious without explanation. The app must feel simple to use without feeling under-featured. If a feature is needed but adds load, it gets a quiet home — not a button on the dashboard.

These three properties trade against each other constantly. When they conflict, **low cognitive load wins for everyday flows; premium/earthy wins for high-attention surfaces like the dashboard hero.**

---

## Editorial principles

### Decorative text earns its keep or doesn't ship

Cedar has historically experimented with "personality" copy — archetype panels ("You are a Steady Oak"), AI-style insight panels ("The Sapling Report"), editorial pull-quotes attributed to philosophers. **These have been removed.** The bar for narrative copy is: *does it tell the user something true and useful about their own money, right now?* If not, it's noise dressed as charm.

The cultivation metaphor lives in the palette, typography, spacing, and the names of things — not in paragraphs of prose. A serif headline reading "Holdings" or "Monthly Growth" does the work. A two-line poem doesn't.

### Color follows data, not chrome

Brand `primary` (forest green) anchors the app and active states. Beyond that, color enters the screen only when the user has data: category badges pull from `Category.color`, share bars cycle through the brand palette, delta pills tint by direction. An empty Cedar is intentionally near-monochrome — color arrives as the ledger fills. This is what makes the app feel like it grows.

### Lines are forbidden; tone does the work

Sectioning is achieved through tonal shifts in the surface palette (`surface` → `surface-container-low` → `surface-container-lowest`), not 1px borders. The one allowed structural break is a "tapered branch" divider — a horizontal gradient that fades to transparent at both edges, used sparingly. If you feel the urge to draw a line, you are reaching for the wrong tool.

### Wealth in serif, utility in sans

Aggregate numbers (net worth, account balances, hero totals) use Cormorant Garamond at Light or Regular. Individual transactions, labels, form fields, and chrome use Inter. Never override the serif's weight — escalate hierarchy with size and color, not boldness. The serif is already designed.

### Two shapes, never mixed in a control

Capsules are controls — buttons, pills, toggles, segmented tracks, chips, search (`AppRadius.full`). Rounded rectangles are surfaces — cards, panels, sheets, and form fields (`AppRadius.xl`). Fields are softly filled, never outlined. Smaller radii are for small inner marks only. A screen that sets a 4pt square beside a capsule beside a 12pt "almost pill" reads as assembled, not designed.

### Capitals are for labels, not sentences

`appLabelStyle` (uppercase, tracked) is for short labels — a field name, a section eyebrow, a figure's caption. A sentence explaining a control uses `appCaptionStyle`, in sentence case. A capitalised sentence is shouted, and harder to read.

### Forms are working surfaces

A sheet's title names the task at sheet size (`appHeadlineSm`), and names it the same way as the button that opened it ("New Transaction"). Its amount is set at form size (`appDisplayMd`), not hero size. An edit sheet opens with nothing selected.

### Generous whitespace, intentional asymmetry

If a layout feels slightly crowded, double the padding. Hero numbers offset left; descriptive context offset right. The grid should breathe.

---

## UX principles

### One primary action per screen, in one place

The global "New Transaction" pill lives in the top-right toolbar of the app shell. Every screen sees the same button in the same place. Screen-specific "+ Add X" affordances (Add Account, Add Category, Set Budget) are rendered as outlined secondary pills inside the relevant surface — same silhouette as the global CTA, less visual weight. This makes navigation predictable without making every screen look the same.

On iPhone the same rule reads the iOS way: each tab's navigation-bar "+" creates that tab's own thing (a transaction on Dashboard and Activity, an account on Accounts, a budget or a category on Spending). See `docs/ios-migration.md`.

### Pills start flows; rectangles commit them

The two button silhouettes encode a real distinction and should not be merged. **Pills** (`PillButton`, capsule, uppercase tiny-label) are entry points — *start something*: the toolbar "New Transaction" CTA, the "+ Add Account" inside a populated surface, the "+ Add Category" inside Categories. **Rectangles** (`AppButton`, rounded rect, mixed-case body) are commits — *finish this form*: the "Save Transaction" / "Save Account" / "Save Changes" at the bottom of every modal sheet. A user should learn once: green pill means "open a flow," green rectangle means "complete the flow." Cancel and other dismissive actions are bare text, shared via `FormSheet`'s footer — never restyled per form.

### Empty states are CTAs, not apologies

When a surface has no data — no accounts, no budgets, no categorized expenses — the empty state shows the action that fills it, in generous whitespace, with at most one short line of context. No illustrations, no apologies, no instructions in paragraph form.

### Hover reveals, doesn't decorate

Per-row actions (edit, delete) reveal on hover. They are not pinned to the row in steady state. This keeps the resting view calm and reserves chrome for moments of intent.

On touch there is no hover; the same principle becomes tap to open, swipe to edit or delete, and long-press for the full action set. The resting row stays identical — it is the same `TransactionRow`.

### One category, many tags

Every transaction has exactly one category — this is what keeps budgets and pie charts cleanly partitioned. Tags are the freeform layer for cross-cutting filters (Subscription, Joint, Business, Reimbursable). When the user asks "where does my money go?", the answer is categories. When they ask "what counts as a subscription?", the answer is tags. These two questions should never be conflated in the UI.

### Trust derived state

Live balances, net worth, spending totals, budget utilization — all derived from the transaction ledger and computed by use cases. The UI never stores cached aggregates and never edits a balance directly. The user changes the world by adding a transaction; everything else is a view.

---

## What the user can do today

A compact inventory. The live source of truth is `Cedar/UseCases/` and `Cedar/UI/Screens/`.

- **Accounts** — Add, edit, delete chequing / savings / credit / investment / cash accounts. View per-period composition, inflow/outflow, sparkline.
- **Transactions** — Manually log; assign one category and any tags; attach a note. Edit and delete. Filter by date, category, tag.
- **Categories** — System defaults seeded; create custom; assign color and icon; mark expense or income. System categories are deletable but not renameable. The same screen manages the tag vocabulary (create, rename, delete) and opens the auto-categorization Rules editor.
- **Budgets** — Create, edit, and delete per-category budgets (weekly / monthly / custom range, with a configurable "nearly spent" point). Each budget is a straight bar (`BudgetMeter`): filled is spent, the tick is today, and past the limit the tick marks the limit and the excess is red. The Mac shows what's left of the monthly budgets together, then a card per budget; on iPhone, budgets and categories share the Spending tab.
- **Net worth & insights** — Live net worth from accounts (assets + asset valuations − liabilities). Category distribution panels. Period-aware account trajectory.

**Backend ready, no UI yet:** Assets, Liabilities, CSV import/export. These have use cases and repositories but have not been surfaced. They are next.

**Deferred:** Multi-currency conversion (each account holds its own currency today; conversion logic for net worth is a Phase 1D task). Recurring transactions (modeled, not surfaced). Receipt OCR, natural-language input, AI valuation — Phase 5.

# Cedar — Design Philosophy
## "The Living Ledger"

> This is the single source of truth for all visual and aesthetic decisions. It is written for both human collaborators and AI agents (Claude Code / Cursor). All UI code must conform to this document. When in doubt, consult this file before making any visual choice.

---

## 1. Creative North Star

Cedar transforms personal finance from a stressful chore into a ritual of reflection. The visual language borrows from high-end editorial magazines and botanical journals. It emphasizes patience and growth through generous whitespace, intentional asymmetry, and a rejection of the rigid, boxy constraints typical of macOS software.

**We are not building a spreadsheet. We are designing a digital sanctuary for wealth.**

---

## 2. Color Palette — "The Forest Floor"

The palette uses organic, warm tones to reduce eye strain and evoke a sense of permanence. Source of truth: `designs/dashboard/code.html`.

### Full Token Reference

| Token | Hex | Usage |
|---|---|---|
| `primary` | `#173124` | Brand primary — forest green. Main CTAs, active nav indicators, key data. |
| `primary-container` | `#2d4739` | Hover/depressed state for primary buttons; dark "Sapling Report" panels. |
| `primary-fixed` | `#ccead6` | Light sage accent. |
| `primary-fixed-dim` | `#b0cdbb` | Muted sage. |
| `on-primary` | `#ffffff` | Text on primary-filled elements. |
| `on-primary-container` | `#98b5a3` | Text on dark primary-container panels. Sage green. |
| `secondary` | `#77574d` | Warm terracotta. Secondary actions and accents. |
| `secondary-container` | `#fed3c7` | Light terracotta tint. Overspend backgrounds. |
| `on-secondary-container` | `#795950` | Text on secondary-container. |
| `tertiary` | `#1f3025` | Deep forest. Tertiary data. |
| `tertiary-container` | `#34463a` | Dark forest container. |
| `tertiary-fixed` | `#d3e8d7` | Light green tint. |
| `surface` | `#fcf9f4` | Base — warm parchment. The "desk" the app lives on. |
| `surface-bright` | `#fcf9f4` | Same as surface; used for glassmorphic elements at 80% opacity. |
| `surface-container-lowest` | `#ffffff` | Maximum elevation — "fine linen paper" sitting on the desk. Cards, inputs. |
| `surface-container-low` | `#f6f3ee` | Subtle step above surface. Sidebar, section backgrounds. |
| `surface-container` | `#f0ede8` | Mid-level container. |
| `surface-container-high` | `#ebe8e3` | Inset "well" for secondary data. |
| `surface-container-highest` | `#e5e2dd` | Deepest nested background. |
| `surface-dim` | `#dcdad5` | Footer weighting, disabled states. |
| `on-surface` | `#1c1c19` | Primary text — near-black, warm toned. Never pure `#000000`. |
| `on-surface-variant` | `#424844` | Secondary text, labels. |
| `on-background` | `#1c1c19` | Same as on-surface. |
| `outline` | `#727973` | Functional borders (accessibility only). |
| `outline-variant` | `#c2c8c2` | Ghost borders at 15% opacity maximum. |
| `error` | `#ba1a1a` | Error states. Not "alert red" — a sophisticated correction tone. |
| `inverse-surface` | `#31302d` | Maximum darkness (near-black). Use instead of pure black. |

### The "No-Line" Rule
Standard 1px borders are **strictly prohibited** for sectioning. Boundaries must be defined solely through tonal transitions:
- Sidebar vs. content area: `surface-container-low` vs. `surface`
- Card vs. background: `surface-container-lowest` vs. `surface-container-low`
- If a structural break is truly unavoidable, use a **Tapered Branch** (see Components).

### The "Ghost Border" Fallback
If accessibility requires a visible stroke (e.g., high-contrast mode), use `outline-variant` at **15% opacity maximum**. Never use a 100% opaque border for layout.

### Primary CTA Fill
All primary calls-to-action use a **solid fill** of `primary` (#173124) with `on-primary` (#ffffff) label text. This matches active navigation chrome, stat panels, and progress accents so CTAs feel intentional and editorial — not decorative. Hover uses `primary-container` (#2d4739), same as the Components section.

---

## 3. Typography — "Sophisticated Contrast"

The pairing is designed to create an immediate visual hierarchy between wealth aggregates (the goal) and transactional data (the process).

### Type Roles

| Role | Font | Size | Weight | Usage |
|---|---|---|---|---|
| Display | Cormorant Garamond | 56pt | Light (300) | Hero numbers — net worth, account totals. Feels "airy and expensive." |
| Headline | Cormorant Garamond | 32pt | Regular (400) | Page titles, section headers. |
| Headline SM | Cormorant Garamond | 24pt | Regular (400) | Sub-section titles, card headers. |
| Title | Inter | 18pt | SemiBold (600) | Column headers, action labels. |
| Body | Inter | 14pt | Regular (400) | All paragraph and list text. |
| Label | Inter | 11pt | Medium (500) | ALL CAPS with +0.05em tracking. Section anchors, metadata, nav items. |

### The Serif/Sans Rule
- **Cormorant Garamond (serif):** All `display` and `headline` tokens. Hero numbers, page titles.
- **Inter (sans-serif):** All `title`, `body`, and `label` tokens. Transactional data, UI labels, form fields.

This distinction is intentional: serif connotes *wealth and permanence*, sans connotes *utility and precision*. Never mix them within the same hierarchy level.

### Note on Numbers
Large aggregate totals (net worth, account balances) always use the Cormorant Garamond Display at weight 300. Granular table values (individual transaction amounts) use Inter Body. The size difference creates an immediate focal point.

### Weight Discipline
- **Never** apply `.fontWeight(.semibold)` (or any other weight override) to a Cormorant headline. The serif is already designed at Regular; bolting on a sans-weight via SwiftUI makes the glyphs look synthesized and breaks the editorial feel.
- Use **size and color**, not weight, to escalate hierarchy on serif text.
- The only places we override Inter weight are inside `appLabelStyle` (already baked-in Medium) and on small icon glyphs that need to sit visually next to body text.

### Card & Section Header Pattern
Each card or major section uses an **eyebrow + title** pair:

1. **Eyebrow** (Label role, uppercase, `on-surface-variant`) sits *above* the title and gives context — e.g. `TRAJECTORY`, `THIS MONTH`, `WHERE MONEY GOES`, `LEDGER`.
2. **Title** (Headline SM, Cormorant Regular, `primary`) is the section name in serif.

This echoes the hero pattern (`AGGREGATE VALUE` above the Display balance) and makes section headers easy to scan without raising serif weight.

---

## 4. Elevation & Depth

Depth is achieved through light and material, not structural lines.

- **Tonal Layering:** Stack surface tiers. A `surface-container-lowest` card on a `surface-container-low` background creates a soft, natural lift — no shadow required.
- **Ambient Shadows:** Floating elements use shadows tinted with `on-surface` (#1c1c19). Blur: 30–50px, opacity: 5%. Mimics natural ambient light, not a digital drop shadow.
- **Glassmorphic Toolbar:** `surface-bright` at 80% opacity + 20–32px backdrop blur. Used for floating bottom bars and overlays.
- **Subtle Wood Grain:** On highest-elevation panels (`surface-container-lowest`), a 2% opacity texture overlay can be applied for tactile, organic depth. Treat as an enhancement, not a requirement.

### Corner Radii
| Token | Value | Usage |
|---|---|---|
| Default | 2pt | Minimal — almost square. Small chips, tags. |
| `lg` | 4pt | Standard cards, inputs. |
| `xl` | 8pt | Large panels, modals. Preferred for most containers. |
| `full` | 12pt | Pills, avatar circles. |

Avoid `none` or overly sharp corners on large containers. The organic feel requires softness.

---

## 5. Components

### Buttons
- **Primary:** Solid `primary` (#173124). Corner radius: `lg` (4pt). Text: `on-primary`. No shadow — on hover, fill shifts to `primary-container` (#2d4739).
- **Secondary:** No fill, `on-surface` text, `primary` icon. Ghost style.
- **Tertiary:** `surface-container-high` background with `on-surface` text.
- On hover: primary shifts to `primary-container` (#2d4739). Transition: `200ms ease-in-out`.

### Input Fields
Inputs feel like "blanks" in a ledger:
- No background fill.
- Bottom-only stroke: 1px `outline-variant`.
- On focus: stroke transitions to 2px `primary`.
- Vertical padding: 16pt. No horizontal padding (aligns to editorial grid).

### Cards & Lists
- **Cardinal Rule:** No divider lines.
- **Separation:** Use 16pt, 24pt, or 32pt of vertical white space between items.
- **Zebra Option (dense lists only):** If readability demands it, alternate between `surface` and `surface-container-low` at a 2–3% opacity delta — no lines.

### Tree Ring Charts (Signature Component)
Replace traditional pie/donut charts with concentric "Tree Ring" motifs. Each concentric ring represents a budget category. Colors: use `primary`, `secondary`, and `tertiary` tokens for the rings. The core of the tree ring displays the aggregate total in Display serif.

CSS reference (from `designs/dashboard/code.html`):
```css
.tree-ring {
  background: repeating-radial-gradient(
    circle at center,
    transparent,
    transparent 15px,
    rgba(23, 49, 36, 0.03) 15px,
    rgba(23, 49, 36, 0.03) 16px
  );
}
```

In SwiftUI: use `Canvas` or layered `Circle` shapes with `trim` to create the rings. Each ring is a `Circle().trim(from:to:).stroke(lineWidth:)` stacked with a `ZStack`.

### Tapered Branch Dividers
Where a structural break is unavoidable (e.g., separating a hero section from a footer), use the Tapered Branch: a horizontal line that is 1px thick at the center and tapers to 0px at the edges, using `tertiary-fixed-dim` (#b7cbbc).

CSS reference: `background: linear-gradient(to right, transparent, #b7cbbc, transparent); height: 1px;`

In SwiftUI: a `Rectangle().fill(LinearGradient(colors: [.clear, Color.tertiaryFixedDim, .clear], startPoint: .leading, endPoint: .trailing)).frame(height: 1)`

---

## 6. Screen-by-Screen Visual Guide

Read the corresponding `screen.png` before implementing each screen. These notes capture the non-obvious details.

### Dashboard (`designs/dashboard/screen.png`)
- Sidebar: "Cedar" in Cormorant Garamond 24pt, "THE LIVING LEDGER" as a Label in Inter uppercase. Active nav item has a right-edge 2px `primary` bar, not a background fill.
- Hero: "AGGREGATE VALUE" label (uppercase Inter) above a Display-weight balance. Delta pill: small rounded capsule with a directional arrow glyph (`arrow.up.right` / `arrow.down.right`) followed by the percentage. Positive uses `primary-fixed` on `primary`; negative uses `secondary-container` on `on-secondary-container`.
- Spending Trajectory ("Net Worth" card): a line chart with a subtle gradient fill. The eyebrow reads `TRAJECTORY` and the title `Net Worth`.
- Budget Health: shows a "Tree Ring" chart with concentric rings + total in the core. Ring colors are sourced from each `Category.color` (not the brand-only triad), so the dashboard echoes the colorful Categories grid. Below the rings: a list of **at most three** dominant categories, each prefixed with an 8pt colored dot — the full leaderboard lives in the Top Categories card below.
- **Top Categories card**: full-width, sits between the chart row and Recent Activity. Renders the top 5 spending categories for the month as a row of equal-width tiles. Each tile: a vivid colored icon badge (`Color.from(categoryColor:)` at 15% fill) + share % overline, the category name in Body, the amount in Headline SM serif, and a thin gradient progress bar tinted with the category color. Empty state: a single line that nudges the user to categorize a few transactions.
- Recent Activity: `TransactionRow` list. Each row sits on a `surface-container-lowest` card with `xl` corner radius. Small icon/emoji-style category badge on the left.

> Dashboard color principle: the Net Worth chart stays in brand `primary`, but every category-driven surface (rings, Top Categories tiles, transaction-row badges) must pull color directly from `Category.color`. The "grayscale" feel on an empty dashboard is intentional — color arrives as the user fills the ledger.

### Accounts (`designs/accounts/screen.png`)
- Three account cards in a row, each labeled with type tag (DAILY, GROWTH, MARKET) in the top-right corner.
- Balance in Display serif (weight 400 here, not 300).
- Under each balance: a thin progress bar showing % of monthly budget used. Color: `primary`.
- Recent Movement section: `TransactionRow` list with richer metadata (account name, relative time like "Today, 10:42 AM").
- **"The Sapling Report" panel:** dark `primary-container` (#2d4739) background, sage-on-dark text. Has "REFINE STRATEGY" button. This is an AI-style insight panel — hardcode placeholder text for Phase 1B, real AI content in Phase 5.
- Asset Allocation: three items (Equities, Fixed Income, Liquidity) each with a thin progress bar. Uses `secondary` (#77574d) for the Liquidity bar to suggest a warning.

### Transactions (`designs/transactions/screen.png`)
- Page title "Transactions" in Headline serif (not Display).
- Two summary stat boxes at top left (Net Outflow, Total Deposits) — dark `primary` background with white text. Plus an Export cluster at top right.
- Filter row: date pill, category pill, tags pill — all ghost style with light `outline-variant` border.
- Table: clean columns — Date, Description, Category, Amount. Category shown as a small badge with colored dot.
- "LOAD MORE ENTRIES" button at bottom — ghost style, centered.
- No pagination numbers — just a simple load-more pattern.

### Categories (`designs/categories/screen.png`)
- Page title "Monthly Growth" in Headline serif at top — not "Categories".
- Hero: Tree Ring chart (large, left ~40%) + editorial copy on the right: *"Your financial forest is deepening."* with italic serif for emphasis. Health Score and Growth Index shown below.
- Allocation Ledger: grid of category cards. Each card shows name, budget, spent (with colored bar), and remaining. Overspent categories show the bar in `secondary` with an "OVERSPENT" badge.
- **"You are a Steady Oak." archetype panel:** full-width dark panel at the bottom, `primary-container` background, Cormorant Garamond Display serif for "Steady Oak" (italic), descriptive Inter body text. This is a personality insight — hardcode for Phase 1B.
- "ADD NEW CATEGORY" card: dashed border, centered `+`, ghost style.

### New Transaction (`designs/new_transaction/screen.png`)
- Page heading: "Record Entry" in Headline serif — not "New Transaction."
- Quote in top-right: italic serif quote ("Wealth consists not in having great possessions, but in having few wants." — Epictetus). Decorative, not interactive.
- Amount input: very large Display serif `$0.00`, input-styled with bottom border only.
- Form fields: Date of Record (with native date picker), Source Account (dropdown), Payee / Entity (text field), Category (dropdown with icon), Identifiers/Tags (chip input).
- Reflections / Memo: a textarea with placeholder "Add a personal note about this allocation..."
- Digital Proof (Receipt): right-side upload zone — dashed `outline-variant` border, "Archive Receipt" label, drag-and-drop hint. Radius: `xl`.
- CTA button at top right: "Save Transaction" — primary solid fill.

---

## 7. Do's and Don'ts

### Do
- Use **generous whitespace**. If a layout feels even slightly crowded, double the padding. The Living Ledger requires room to breathe.
- **Serif for wealth, sans for utility.** Never break this rule.
- **Embrace asymmetry.** Offset hero numbers to the left and descriptive text to the right.
- Use `primary` (#173124) as the only brand-action color. System Blue is never used.
- Keep icon weight "Light" or "Thin" to match Inter's stroke width.

### Don't
- Don't use pure black (`#000000`). Use `inverse-surface` (#31302d) for maximum darkness.
- Don't use sharp corners (`none` or `sm`) on large containers. Minimum `lg` (4pt) for cards.
- Don't draw lines. If you feel the urge to add a separator, use a background tonal shift instead.
- Don't use "Alert Red" for errors. Use `error` (#ba1a1a) — a correction tone, not a warning klaxon.
- Don't add shadows to buttons. Color shift is the only hover signal.
- Don't use "System Blue" anywhere. Every interactive color derives from the Forest Floor palette.

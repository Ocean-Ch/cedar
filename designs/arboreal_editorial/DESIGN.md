# Design System Strategy: The Living Ledger

## 1. Overview & Creative North Star
This design system is built to transform personal finance from a stressful chore into a ritual of reflection. Moving away from the "disposable" aesthetics of traditional fintech, we embrace a Creative North Star titled **"The Living Ledger."** 

The visual language borrows from high-end editorial magazines and botanical journals. It emphasizes patience and growth through generous whitespace, intentional asymmetry, and a rejection of the rigid, boxy constraints typical of macOS software. We are not building a spreadsheet; we are designing a digital sanctuary for wealth.

## 2. Colors: The "Forest Floor" Palette
The palette utilizes organic, warm tones to reduce eye strain and evoke a sense of permanence.

*   **Primary Roles:** Use `primary` (#173124) and `primary-container` (#2d4739) for brand-heavy moments. 
*   **Neutral Foundation:** The `surface` (#fcf9f4) acts as our warm parchment base. Use `surface-container-lowest` (#ffffff) for the highest-elevation cards to simulate "fine linen paper" sitting on the desk.

### The "No-Line" Rule
Standard 1px borders are strictly prohibited for sectioning. Boundaries must be defined solely through tonal transitions. To separate a sidebar from a main content area, transition from `surface` to `surface-container-low`. To separate a card from the background, use the delta between `surface` and `surface-container-lowest`.

### Surface Hierarchy & Nesting
Treat the UI as a series of physical layers:
1.  **Base Layer:** `surface` (The parchment).
2.  **Sectional Layer:** `surface-container-low` (The desk).
3.  **Interactive Layer:** `surface-container-lowest` (The paper card).
4.  **Nested Detail:** `surface-container-highest` (The inset "well" for secondary data).

### The "Glass & Gradient" Rule
For macOS-specific elements like floating toolbars, use a glassmorphic approach. Use `surface-bright` at 80% opacity with a 20px-32px backdrop blur. For primary CTAs, use a 15° linear gradient from `primary` (#173124) to a lighter sage derived from `on-primary-container` (#98b5a3).

## 3. Typography
Our typography pairing is an exercise in "Sophisticated Contrast."

*   **The Authority (Serif):** All `display-` and `headline-` tokens use **Cormorant Garamond**. This brings an editorial, "Old World" prestige to the app. Hero numbers (e.g., account balances) should use `display-lg` at weight 300 to feel light, airy, and expensive.
*   **The Utility (Sans):** All `title-`, `body-`, and `label-` tokens use **Inter**. This ensures that dense financial data remains legible and functional. 

**Note on Numbers:** Always use the Serif for large aggregate totals and the Sans for granular table data. This distinguishes "Wealth" (the goal) from "Transaction" (the process).

## 4. Elevation & Depth
In this system, depth is a result of light and material, not structural lines.

*   **Tonal Layering:** Depth is achieved by "stacking" the surface tiers. A `surface-container-lowest` card should sit atop a `surface-container-low` background to create a soft, natural lift.
*   **Ambient Shadows:** Floating elements (like glassmorphic toolbars) must use shadows tinted with charcoal (`on-surface`). Use a blur radius of 30px-50px with an opacity of 5%—this mimics natural ambient light rather than a harsh digital drop shadow.
*   **The "Ghost Border" Fallback:** If accessibility requires a stroke (e.g., in high-contrast modes), use the `outline-variant` token at 15% opacity. Never use a 100% opaque border.
*   **Subtle Wood Grain:** On high-elevation panels (`surface-container-lowest`), a 2% opacity "wood grain" texture overlay can be applied to give the UI a tactile, organic soul.

## 5. Components

### Buttons
*   **Primary:** Gradient (15°) from `primary` to `primary-container`. Corner radius: `md` (0.375rem).
*   **Secondary:** Ghost style. No background, `on-surface` text with a `primary` icon.
*   **Tertiary:** `surface-container-high` background with `on-surface` text.

### Cards & Lists
*   **The Rule:** No dividers. Use vertical whitespace (16px, 24px, or 32px) to separate items.
*   **Lists:** For transaction lists, use alternating tonal shifts (zebra striping) between `surface` and `surface-container-low` at a very subtle 2-3% opacity delta if separation is needed for readability.

### Tree Ring Charts
Our signature data visualization. Replace traditional pie charts with concentric "Tree Ring" motifs. Each ring represents a budget category. Use `primary`, `secondary`, and `tertiary` tokens for the ring colors. The "core" of the tree ring displays the total aggregate in `display-sm` (Serif).

### Tapered "Branch" Dividers
Where a structural break is unavoidable (e.g., separating a hero section from a footer), use the Tapered Branch. This is a horizontal line that is 1px thick at the center and tapers to 0px at the edges, using the `secondary-fixed-dim` color.

### Input Fields
Inputs should feel like "blanks" in a ledger. Use a bottom-only stroke (1px) in `outline-variant`. When focused, the stroke transitions to a 2px `primary` line.

## 6. Do's and Don'ts

### Do:
*   **Use Generous Whitespace:** If a layout feels "crowded," double the padding.
*   **Prioritize Hierarchy:** Use the size difference between `display-lg` (Serif) and `body-sm` (Sans) to create an immediate focal point.
*   **Embrace Asymmetry:** Offset your hero numbers to the left and descriptive text to the right to create an editorial feel.

### Don't:
*   **Don't use "System Blue":** Our primary action color is always the `primary` forest green gradient.
*   **Don't use sharp corners:** Avoid `none` or `sm` roundedness for large containers; stick to `lg` (0.5rem) or `xl` (0.75rem) to maintain an organic feel.
*   **Don't use heavy lines:** If you feel the urge to draw a line, try using a slightly darker `surface-container` background instead.
# Design System Specification: The Digital Atelier

## 1. Overview & Creative North Star
This design system is anchored by the **"Digital Atelier"** North Star. Unlike standard productivity tools that feel utilitarian and rigid, this system treats the interface as a high-end editorial workspace—refined, precise, and bespoke. 

We break the "template" look by prioritizing **intentional asymmetry** and **breathable compositions**. In this system, we do not fill space; we curate it. The experience should feel like a premium macOS application: native yet elevated, leveraging a "Slate-on-Slate" aesthetic that replaces aggressive shadows with tonal depth and masterful white space.

---

## 2. Color & Surface Philosophy
The palette is a sophisticated range of desaturated slates and cool grays, anchored by deep navy accents. We avoid the "digital-blue" default, opting for colors that feel like dyed paper or brushed metal.

### The "No-Line" Rule
Traditional 1px solid borders for sectioning are strictly prohibited. Layout boundaries are defined exclusively through **Background Shifting**. To separate a sidebar from a main content area, transition from `surface` to `surface-container-low`. 

### Surface Hierarchy & Nesting
Treat the UI as a physical stack of materials.
- **Base Layer:** `surface` (#f7f9fb)
- **Primary Workspaces:** `surface-container-lowest` (#ffffff) for maximum focus.
- **Utility Layers:** Use `surface-container` (#e8eff3) and `surface-container-high` (#e1e9ee) to nest smaller panels within larger ones. 
*Note: Each level of nesting should feel like a step toward the user, achieved by subtle shifts in the gray value, not structural lines.*

### Glass & Soul
Main CTAs and Hero elements should utilize a **Signature Texture**: a soft, linear gradient from `primary` (#545f73) to `primary-container` (#d8e3fb) at a low 15-degree angle. This adds a "silky" professional polish that flat fills cannot replicate.

---

## 3. Typography
The typography system uses a dual-sans approach to create an editorial rhythm. We pair **Manrope** for expressive headers with **Inter** for high-performance utility.

| Level | Token | Font | Size | Weight | Character Spacing |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Display** | `display-lg` | Manrope | 3.5rem | 600 | -0.04em |
| **Headline**| `headline-sm`| Manrope | 1.5rem | 500 | -0.02em |
| **Title**   | `title-md`   | Inter | 1.125rem| 600 | -0.01em |
| **Body**    | `body-md`    | Inter | 0.875rem| 400 | 0 |
| **Label**   | `label-sm`   | Inter | 0.6875rem| 700 | +0.05em (All Caps) |

**Editorial Intent:** Use `display-lg` with generous top-padding to create an "Entry Point" for pages. Labels should always be uppercase with slight letter-spacing to act as "Anchors" for the eye in a minimal layout.

---

## 4. Elevation & Depth
In the Digital Atelier, we do not use "Drop Shadows" in the traditional sense. We use **Tonal Layering**.

*   **The Layering Principle:** Place a `surface-container-lowest` card on a `surface-container-low` background. The contrast (100% white on a soft gray) creates a natural lift.
*   **The Ghost Border:** If a boundary is required for accessibility (e.g., in high-contrast modes), use `outline-variant` (#a9b4b9) at **15% opacity**. This creates a "suggestion" of a container rather than a hard cage.
*   **Ambient Shadows:** For floating menus (macOS style), use a `64px` blur with `on-surface` (#2a3439) at **4% opacity**. It should feel like a soft glow, not a shadow.
*   **Glassmorphism:** For overlays, use `surface-container-lowest` at 80% opacity with a `20px` backdrop-blur. This integrates the element into the background colors.

---

## 5. Components

### Buttons
*   **Primary:** Fill with `primary` (#545f73), text in `on-primary` (#f6f7ff). Radius: `md` (0.375rem).
*   **Secondary:** Ghost style. No fill, `outline-variant` at 20% opacity. Text in `on-surface`.
*   **Interaction:** On hover, primary buttons shift to `primary-dim` (#485367). Avoid "Pop" animations; use `200ms ease-in-out` transitions.

### Input Fields
*   **Style:** No background fill. A bottom-only "Ghost Border" using `outline-variant` at 30%.
*   **Focus:** Transition the bottom border to `primary` (#545f73) with a width of 1.5px.
*   **Padding:** 1rem vertical, 0 horizontal. This aligns text directly with the editorial grid.

### Cards & Lists
*   **Cardinal Rule:** Forbid the use of divider lines.
*   **Separation:** Use `32px` or `48px` of vertical white space from the spacing scale. If items are dense, use alternating backgrounds between `surface` and `surface-container-low`.

### The "Atelier" Toolbar
A specialized component for this system. A floating, glassmorphic bar at the bottom center of the viewport. 
*   **Background:** `surface-container-lowest` at 70% opacity.
*   **Blur:** `32px`.
*   **Shadow:** Ambient (4% opacity).
*   **Border:** 0.5px `outline-variant` at 10% opacity.

---

## 6. Do’s and Don’ts

### Do
*   **Do** use asymmetrical margins (e.g., a 2:1 ratio for left vs. right margins) to create an editorial feel.
*   **Do** utilize `surface-dim` (#cfdce3) for footer areas to "weight" the bottom of the page.
*   **Do** ensure all icons are "Light" or "Thin" weight to match the Inter/Manrope stroke width.

### Don’t
*   **Don't** use pure black (#000000). Use `inverse_surface` (#0b0f10) for maximum darkness.
*   **Don't** use shadows on buttons. Let the color shift handle the elevation.
*   **Don't** crowd the edges. If a component feels "okay," add another 8px of padding. The Digital Atelier requires room to breathe.
*   **Don't** use "Alert Red" for errors. Use the sophisticated `error` (#9f403d) which feels like a professional correction rather than a digital warning.
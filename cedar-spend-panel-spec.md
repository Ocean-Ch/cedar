# Cedar — Spend Panel Spec

## Overview

The Dashboard shows *how much you have* (Net Worth: hero figure, trend line,
period delta) and *how it's allocated* (Budget Health, Top Categories) — but
nothing answers *how much you spent, and is that more or less than usual* at a
glance. Today that number exists only as a small "Tracked Total" readout in
the corner of the Top Categories card, with no trend and no comparison.

This spec defines a **Spend** panel that gives that number the same
first-class treatment Net Worth already gets: a headline figure, a
period-over-period delta, and a trend visualization — with the existing
category breakdown living underneath as supporting detail, not a separate
card.

This is a behavior spec, not an implementation plan. It defines what the
feature does and the product decisions behind it; it deliberately does not
prescribe how to build it.

---

## What "spend" means here

Identical to what the existing Top Categories "Tracked Total" already
represents today — no new definition. Same transaction set, same handling of
the user's transfer-inclusion preference. The panel is a new presentation of
an existing number, not a new metric.

---

## Headline

- A big figure reading as "total spent this period" — copy should read
  naturally (e.g. an eyebrow label like "SPEND · THIS MONTH" above a plain
  currency figure), not a literal sentence in the serif wealth typeface.
  Follow the same structural pattern the Aggregate Value header already uses:
  small uppercase label → big figure → inline delta pill.
- Period is always the current calendar month, month-to-date — matching the
  cadence Budget Health already uses. No custom date-range picker for the
  headline itself.
- Zero-activity state: headline reads "$0 spent this month" (or equivalent
  empty copy) rather than being left blank. No delta pill in this state —
  there's nothing meaningful to compare.

## Period-over-period delta

- Compares month-to-date spend against spend during the **same day-range** in
  the previous calendar month (1st through today's day-of-month) — not against
  the prior month's full total. Comparing a partial month to a complete one
  produces a misleading swing every time a new month starts, so the comparison
  must be apples-to-apples.
- If there is no prior month of data at all (new user, first month), suppress
  the delta pill entirely rather than fabricating a baseline.
- **Sign/color convention is inverted relative to Net Worth.** More spending
  is the undesirable direction, so:
  - Spend increased vs. last period → arrow points up, but rendered in the
    "warm/attention" tint, not the "positive" tint.
  - Spend decreased vs. last period → arrow points down, rendered in the
    "positive" tint.
  - The arrow direction is always literal (up = more, down = less); only the
    positive/negative *connotation* flips. This mirrors how a credit
    account's "paid down" flow already reads as positive despite being a
    negative cash movement — same house convention, applied here.

## Trend visualization

- A **bar chart, one bar per calendar month**, height = total spend that
  month, current month highlighted/emphasized as the rightmost bar. This is
  the recommended shape — spend is a periodic total that resets each month,
  so a month-over-month bar comparison directly supports the "am I trending
  up or down" question the delta pill already raises. (A cumulative
  within-month line, mirroring Net Worth's chart literally, was considered
  and rejected: it answers "how am I pacing this month" rather than "is this
  month higher or lower than usual," which is the question actually being
  asked.)
- Default lookback: 6 months, no range picker required. A picker (3M / 6M /
  1Y) is a reasonable future enhancement, not a requirement.
- Empty/pre-history state follows the same convention as the Net Worth
  chart's flat pre-data line — never an empty void.

## Category breakdown

- The existing category share bar + legend (today's "Top Categories" card)
  becomes this panel's detail section, directly beneath the hero and trend
  chart — not a separate adjacent card.
- The category breakdown's total must always equal the panel's headline
  figure. One number, shown twice at different levels of prominence, never
  two numbers that can drift apart.

## Placement

- Dashboard layout today: [Net Worth | Budget Health] row, then a full-width
  Top Categories row below.
- New layout: [Net Worth | Budget Health] row is unchanged. The row below
  becomes **Spend** — same footprint, absorbing what Top Categories showed
  plus the new hero/delta/chart above it. No net increase in panel count or
  vertical scroll.

## Multi-currency (FX) behavior

- Governed by the same `Convert` / `Per-currency` setting Net Worth already
  uses — no separate toggle for Spend.
- **Convert mode:** single figure, no special handling.
- **Per-currency mode:** the headline renders every currency inline with an
  explicit prefix on each (e.g. `US$1,200 · CA$600`), matching the Net Worth
  hero's treatment exactly.
- The delta percentage and the trend chart are **always computed in
  converted terms**, regardless of the display setting. Only the headline's
  literal figure branches on the aggregation mode — there is no per-currency
  delta pill and no per-currency trend chart. Splitting the trend or the
  comparison per currency multiplies the chart/pill count and defeats the
  point of a glanceable summary.
- **Overflow edge case:** in per-currency mode with 3+ currencies, the
  headline string plus its delta pill may not fit on one line. This is not
  spend-specific — the Net Worth hero has the identical risk today. Solve it
  once, as a shared rule both hero numbers use (e.g. wrap to a second line,
  or cap to the top 2 currencies by magnitude with a "+N more" affordance).
  Treat this as an accepted, low-priority edge case rather than a blocker —
  it degrades gracefully, it doesn't break.

---

## Explicitly out of scope

- A custom date-range picker for the headline period (always current month).
- Per-currency delta pills or per-currency trend lines.
- Redefining what counts as "spend" — this reuses the existing definition
  verbatim.
- Any change to Budget Health — Spend and Budget Health remain separate,
  independent panels (Spend has no concept of a budget ceiling).

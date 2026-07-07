# Spec — Categorization pipeline: rules UI, LLM layer, review queue

Status: draft for review · Follows PR #22 (Plaid PFC auto-categorization) · Relates to roadmap item 1C (Rules UI)

## Background — what exists today

More of this is already built than the feature request assumes. Current state on `main`:

| Piece | State |
|---|---|
| Deterministic rule engine | **Built, no UI.** `Rule` entity, `RuleCondition`/`RuleAction` (JSON in `rule` table since Migration 001), `RuleEngine` helper, full CRUD use cases (`Create/Update/Delete/Get/ReorderRules`), `GRDBRuleRepository`. |
| Rule execution order | **Already runs before the Plaid map.** `PlaidSyncEngine.applyPage` applies `RuleEngine` first, then `suggestPlaidCategory` fills only a still-`nil` category. CSV import (`ImportTransactionsUseCase`) also runs rules. |
| Plaid PFC map | Built (PR #22): `PlaidCategoryMapper` + inline sync pass + `SuggestCategoriesUseCase` backfill after every sync. |
| Review flag | `needsReview` is set `true` on every Plaid import and **never cleared by anything**. No UI reads it. |
| Category provenance | Not tracked — a user-set category is indistinguishable from an auto-set one. |

So the work is: (1) give the existing rule engine a UI and fix its lifecycle gaps, (2) add the LLM layer behind it, (3) build the review queue, and (4) add the provenance plumbing the other three need.

### Known gaps this spec fixes

- **G1 — dangling category ids from rules.** `RuleEngine.applyAction(.setCategory)` writes the id unguarded, and `DeleteCategoryUseCase` reassigns transactions but never touches rules. A rule pointing at a deleted category silently writes a dangling `categoryId`. (The Plaid map is guarded; rules are not.)
- **G2 — rules don't backfill.** `SuggestCategoriesUseCase` only applies the Plaid map. Creating a rule today never touches the existing backlog.
- **G3 — `needsReview` has no lifecycle.** Set on import, cleared nowhere, shown nowhere. The queue grows forever, invisibly.
- **G4 — layer numbering drift.** PR #22 and some code comments call the Plaid map "Layer 1". This spec renumbers canonically (below); update comments opportunistically.

## Goals / non-goals

**Goals**
- User-authored deterministic rules, managed in UI, running before the Plaid map (already the execution order — make it visible and correct).
- An on-device LLM layer behind the deterministic layers, steered by user-written prose guidance. Free layers only — no paid API.
- A review queue for whatever survives all layers, with one-tap categorize and "always do this" rule creation.
- Provenance on every auto-set category, so re-runs and review are safe and legible.

**Non-goals**
- BYOK / cloud LLM (assessed earlier, deferred).
- LLM-suggested deterministic rules (roadmap Phase "AI"; the provenance column enables it later).
- Splitting transactions, multi-category, or tag suggestions from the LLM.

## The pipeline (canonical layer numbering)

On every new transaction (Plaid sync inline pass, CSV import, and the post-sync backfill), layers run cheapest-first; each layer only fills a still-`nil` `categoryId`:

```
L1  User rules        deterministic, user-authored     → categorySource = "rule"
L2  Plaid PFC map     deterministic, built-in          → categorySource = "plaid"
L3  On-device LLM     FoundationModels, prose-steered  → categorySource = "llm"
L4  Manual review     human, via review queue          → categorySource = "manual"
```

Transfers stay excluded end-to-end: any row with `transferPairId != nil` (or that the sync engine pairs later) is skipped by every layer and by the review queue.

A new `CategorizationPipeline` helper (in `Helpers/`, like `RuleEngine`) owns the L1→L2 sequencing and the shared guard against the live category set, so `PlaidSyncEngine`, `ImportTransactionsUseCase`, and `SuggestCategoriesUseCase` stop each hand-rolling the order. L3 stays outside it (async, availability-gated — see below).

## Provenance: `categorySource` (Migration 005)

New nullable text column on `transaction`: `categorySource ∈ {"manual","rule","plaid","llm"}`, `nil` when uncategorized. Backfill in the migration: rows with a non-nil category get `"manual"` if `importSource` is nil, else `"plaid"` (best effort; PR #22 rows were map- or user-set and we can't distinguish — `"plaid"` is the safe default since it keeps them re-derivable).

Rules it enforces everywhere:
- Only `nil`-category rows are auto-categorized (unchanged), and **auto layers may overwrite only their own or cheaper-layer output on explicit re-runs** — never `"manual"`.
- User sets/edits a category anywhere in UI → `"manual"` + `needsReview = false`.
- `DeleteCategoryUseCase` reassignment keeps the existing source if reassigned, clears source to `nil` if the category becomes nil.

This is what makes "re-apply rules to existing transactions" safe, powers provenance badges in review, and later enables "the LLM noticed you always recategorize X" suggestions.

## `needsReview` semantics (new, gives the flag meaning)

- **L1 rule match → `needsReview = false`.** The user authored the rule; its output is their stated intent. (Change from today, where even rule-matched imports queue for review.)
- **L2 Plaid map → stays `true`.** Categorized-but-unconfirmed; shows as a suggestion in review.
- **L3 LLM → stays `true`.** Same — LLM output is always a suggestion, never silently trusted.
- **Review approve / manual categorize → `false`.**

The review queue therefore has two buckets: **Uncategorized** (all layers passed) and **Suggested** (L2/L3 filled it, unconfirmed). Default view: Uncategorized; Suggested is one segment away with bulk-approve.

## L1 — Deterministic rules

### Engine fixes (before any UI)

- **Guard (G1):** `RuleEngine.apply` gains a `validCategoryIds: Set<UUID>` parameter; `.setCategory` to a missing id is a no-op. Callers already fetch the live set for the Plaid guard — pass the same set.
- **Category deletion (G1):** `DeleteCategoryUseCase` gains the rule repo. Rules whose action targets the deleted category: if `reassignTo` is provided, retarget the action; otherwise set `isActive = false`. Never silently delete a rule — the Rules UI shows deactivated-because-broken rules with a "category was deleted" note so the user can retarget or delete.
- **Backfill (G2):** `SuggestCategoriesUseCase` becomes the pipeline backfill — L1 then L2 over `needsReview && uncategorized` rows (it currently runs L2 only). Since it already runs after every sync, a newly created rule takes effect on the backlog at the next sync — plus an immediate explicit run on rule create/edit (below).

### Condition vocabulary (v1 additions)

Existing: `merchantContains`, `amountGreaterThan`, `amountLessThan`. Add:

- `noteContains(String)` — CSV imports often carry the raw descriptor in `note`.
- `accountIs(UUID)` — scope a rule to one account.
- `isExpense` / `isIncome` — amount-sign predicates (disambiguates e.g. "Amazon" purchase vs refund).
- `allOf([RuleCondition])` — AND-composition, so "merchant contains X *and* account is Y" is one rule. (JSON encoding is already type-tagged; recursive case is a compatible extension. UI shows it as a list of condition rows.)

Not in v1: regex, date ranges, `anyOf` (a second rule *is* anyOf).

### Rules UI

- **Management screen** (roadmap 1C): new "Rules" screen reachable from a header action on Categories ("Rules…") and from Settings. List = drag-to-reorder (priority), toggle (isActive), broken-rule badge, swipe/context delete. Editor = name, condition rows (add/remove, per the vocabulary above), one action (category picker / tag picker / rename-merchant), live preview: "would match N existing transactions" with a sample list.
- **Create-from-transaction** (the primary creation path in practice): context-menu / review-queue action "Always categorize like this…" on any transaction → pre-filled editor (`merchantContains: <merchant>`, action = the category just chosen). One confirm.
- **On save/edit of a rule:** run the backfill immediately and toast the result ("Categorized 12 transactions"). Scope: uncategorized rows always; optionally rows with source `rule`/`plaid`/`llm` behind an "also re-apply to auto-categorized" toggle in the editor footer. Never `manual` rows.

## L3 — On-device LLM (FoundationModels)

### Feasibility, honestly

- Requires macOS 26 / iOS 26 + Apple Intelligence enabled + Apple Silicon. Deployment target is macOS 15.0, so: weak-link `FoundationModels`, gate with `#available(macOS 26, *)` **and** `SystemLanguageModel.default.availability`. When unavailable, the layer simply doesn't exist — no UI, no errors; L2's leftovers just land in review. Your machine is on macOS 26, so it's live for you.
- The on-device model is small (~3B). Picking one of ~20 category names given merchant/amount/date is squarely within its ability *if* output is constrained — use guided generation with a `DynamicGenerationSchema` whose category field is an enum of the **live** category names (this also makes routing to custom categories work, which L2 by design cannot do). Include an explicit "unsure" member; unsure → stays uncategorized → review.
- FoundationModels is async-only. The codebase is deliberately sync; this is the one seam that genuinely needs async. Containment: a new **infrastructure** engine (peer of `PlaidSyncEngine`, not a use case) — `Cedar/Intelligence/LLMCategorySuggester.swift` — with the only `async` surface in the app. `BankSyncCoordinator` kicks it off in a background `Task` *after* sync + deterministic backfill complete; it batches remaining uncategorized non-transfer rows (~15/prompt), writes suggestions through the normal repos (`categorySource = "llm"`, `needsReview` stays true), and posts a completion count. No sync path ever blocks on it.

### Prose rules

Stored as an ordered list of short prose entries (add/toggle/delete in Settings → Categorization), e.g. *"Anything from 'Bilt' is Rent, not Fees"*, *"Costco is Groceries unless over $300, then Shopping"*. The list is injected into the instructions block of every categorization prompt. This is deliberately **guidance, not a guarantee** — the UI copy must say so ("The assistant follows these when it can"). Anything the user needs to be deterministic belongs in an L1 rule; the review queue's "always do this" flow is the escape hatch when prose doesn't stick.

Why behind (not ahead of) the deterministic layers: L1/L2 are free, instant, and predictable; the LLM only sees what they couldn't place, which also keeps per-sync inference small.

### Prompt shape (sketch)

- Instructions: task framing + live category list (name, kind, income/expense) + the prose rules.
- Input per row: merchant, amount + sign, date, account name, Plaid PFC string when present (it's a useful hint even when the map had no bucket).
- Output (guided): `[{index, category: <enum of live names + "unsure">}]`. No confidence scores in v1 — "unsure" is the confidence mechanism.

## L4 — Review queue

Lives inside the **Transactions** screen (reuses `TransactionRow`, filters, editing) rather than a new sidebar item:

- A "Needs review (N)" filter chip/segment, visible only when N > 0, with the Uncategorized / Suggested sub-segments described above.
- Row actions: category picker (sets `manual`, clears flag), **Approve** (suggested rows: keep the suggested category, clear flag), **Approve all** (bulk, per sub-segment), "Always categorize like this…" (→ L1 create-from-transaction), Dismiss (clear flag, leave uncategorized — for rows that are legitimately nothing, e.g. one-off reimbursements the user doesn't budget).
- Provenance badge on suggested rows (small "Plaid" / "AI" tag via design tokens) so the user knows what they're approving.
- **Dashboard nudge card**: "N transactions to review" → deep-links to the filter. This is what stops the queue from silently growing (G3).

## Edge cases

- **Transfers**: excluded from every layer and the queue (`transferPairId != nil`); if the sync engine pairs a previously suggested row into a transfer, its category and source are cleared.
- **Pending → posted**: the reconcile path keeps user fields; it must also keep `categorySource`/`needsReview` as-is.
- **Deleted category, again**: the same live-set guard covers L3 (a stale LLM batch result for a just-deleted category is dropped on write).
- **Rule renames merchant (`setMerchantName`)**: runs before `merchantContains` evaluation of *later* rules (priority order already handles this); document in the editor that rules see the mutated transaction.
- **CSV imports**: go through the same pipeline; they already run L1, and gain L2 (no-op without `plaidCategory`) and L3 eligibility.

## Open decisions (defaults chosen; flag if you disagree)

1. **L1 match clears `needsReview`** — recommended and specced above; the alternative (everything queues) is what exists today and buries the queue.
2. **LLM output is suggest-only** — specced. Could later add a setting ("auto-apply assistant categorizations") once trust is established.
3. **Rules screen placement** — specced as its own screen reachable from Categories + Settings. Alternative: a tab within Categories.
4. **Prose rules as a list** vs one free-text box — specced as a list (toggle/reorder mirrors L1 rules; keeps prompts tidy).

## Milestones (each independently shippable)

1. **M1 — Pipeline + provenance (backend only).** Migration 005 (`categorySource`), `CategorizationPipeline` helper, rule-output guard, `DeleteCategoryUseCase` rule handling, backfill runs L1+L2, `needsReview` semantics change. Unit tests throughout.
2. **M2 — Rules UI.** Management screen, editor with new condition vocabulary, create-from-transaction, retro-apply on save.
3. **M3 — Review queue.** Transactions filter + sub-segments, approve/dismiss/bulk, provenance badges, Dashboard nudge.
4. **M4 — LLM layer.** `LLMCategorySuggester` + availability gating, prose-rules list in Settings, post-sync background pass, Suggested-bucket integration (lands naturally in M3's UI).

M1 unblocks everything and fixes real correctness gaps regardless of the rest. M2/M3 can land in either order; M4 last.

# Plaid Integration — Working Notes

Living notes for the Plaid BYOK integration. Shipped items are one-liners
(rationale lives in git history); **open items** below are proposals to discuss
*before* building.

## Shipped & verified

- Debts carry **negative** balances (sign-based ledger) → net worth correct. ✓ verified live (+213,535.80 → −40,452.32)
- Exact-decimal import — no binary-float tails (`23631.9805`, not `…0512`). ✓ verified live
- Per-account **Unlink** — stops syncing one account, keeps it + its history. ✓ verified live (12→11 links, account + 18 txns survived)
- **Two-sided transfer pairing** — both legs share a `transferPairId` → leave spending. ✓ unit-tested (sandbox emits one-sided only)
- Bank Sync **action pills** + cleaner Manage Accounts list (dividers, anchored Unlink). ✓
- Debug read-only localhost API for agent verification (see `AGENTS.md`).

_(The original five "gaps" write-ups were removed — all closed. See `git log`.)_

## Open — to discuss

### A. Relink / link accounts without re-connecting

**Problem.** After Unlinking an account — or when the bank opens a *new* one —
there's no way to (re)link it short of Disconnecting the whole institution and
re-Linking (which re-creates accounts unless mapped to existing).

**Feasible without re-auth.** `/accounts/get` returns *all* of an Item's accounts
from the stored access token, so Cedar can list the institution's accounts and
offer to link any that aren't currently mapped — **no new Plaid Link flow**.

**Proposed.** In Manage Accounts, split into:
- **Linked** — current mappings, each with Unlink (today's list).
- **Available** — Plaid accounts with no link → "Link" → reuse the mapping flow
  (create-new / link-to-existing). Re-linking an unlinked account re-attaches to
  its existing Cedar account, so history reconnects.

Populate "Available" from `/accounts/get`. **Open Q:** fetch automatically when
the sheet opens, or behind an explicit "Check for new accounts" button (one
network call against the user's BYOK quota)?

### B. Where the bank-sync flow lives

**Question (yours).** Today everything sits under Settings → Bank Sync.
Connecting a bank is really about *accounts*; burying it in Settings hurts
discovery for a core feature.

**Proposed split.**
- **Accounts screen** — the visible entry point: "Connect a bank" / "Add linked
  account", plus a per-account "synced via {institution}" indicator.
- **Settings** — keep the plumbing: BYOK credentials, institution Disconnect,
  sync status / diagnostics.

**Rationale.** Matches Mint / Monarch / Copilot — add-account is action-oriented
and lives with accounts; institution admin stays in settings. Connect logic
already lives in `BankSyncCoordinator`, which an Accounts entry point can drive
without duplication.

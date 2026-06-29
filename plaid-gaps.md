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
- **Shared bank-sync flow host** — `BankSyncCoordinator` is container-owned;
  its credentials/Link/mapping sheets + disconnect/unlink alerts live in a
  reusable `.bankSyncFlow` modifier so Settings *and* Accounts drive the same
  instance.
- **Connect entry on Accounts (split)** — "Connect Bank" pill in the ledger
  controls + a "Connect your bank" onboarding card (until the first
  institution links), plus a per-account **"synced · {institution}" badge**
  that taps open a popover to unlink inline. Settings' Bank Sync card is
  unchanged. ✓ verified live (badges on 11 linked accounts; unlinked card has none)
- **Relink via Manage Accounts** — Linked/Available split; "Check for new
  accounts" calls `api.getAccounts`, diffs against `plaid_account_link`, lists
  the unmapped ones; each → Link reuses the mapping sheet (one row,
  `deletesConnectionOnCancel: false`). Link-to-existing reconnects history.
  ✓ verified live (relinked Plaid Credit Card → existing account kept its 18 txns, balance −410)

_(The original five "gaps" write-ups were removed — all closed. See `git log`.)_

## Next — nothing queued

The Accounts/Settings split and on-demand relink are shipped. Open ideas if
they come up later: surface a "link this account" affordance for *manual*
(never-linked) accounts directly on the Accounts cards, and clear a
connection's Available cache on disconnect (currently harmless — the UI only
renders Available for live connections).

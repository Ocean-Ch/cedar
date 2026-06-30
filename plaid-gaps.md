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
- **Recover a previous connection** — when a `plaid_connection` row is lost but
  its Keychain access token (the Plaid Item / slot) survives, Settings → Bank
  Sync offers Restore (rebuild the row on the existing token, auto-link by name
  to existing accounts, sync + reconcile — no new Link, no new slot) and Forget
  (best-effort `/item/remove`, then drop the token). Access tokens are now
  **env-namespaced** (`…<id>` prod / `…<id>.sandbox`) so detection never mixes
  environments, and `make reset-sandbox-db` purges sandbox tokens (the main
  source of orphan accumulation). ✓ verified live (sandbox: rebuilt connection
  + 12 links by name, 48 txns preserved via sync dedup, no new slot)

_(The original five "gaps" write-ups were removed — all closed. See `git log`.)_

## Next — open items

- **Root-cause connection loss (deferred).** A production TD connection was
  found with its `plaid_connection` row, links, and transactions gone but the
  4 accounts surviving — and its access token absent from the Keychain too, so
  Recover can't help (it needs the token). Most likely an old **Disconnect**
  (deletes token + connection, keeps accounts; TD had no synced txns to keep).
  Recover protects against *DB-row* loss only; if the token is also lost, a
  fresh Link is required. Worth confirming nothing silently nukes tokens.

Smaller ideas: a "link this account" affordance for *manual* (never-linked)
accounts on the Accounts cards; clear a connection's Available cache on
disconnect (currently harmless — the UI only renders Available for live
connections).

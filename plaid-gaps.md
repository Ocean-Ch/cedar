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

## Next — decided, not yet built

### A. Relink / link accounts via explicit refresh

Decided: **on-demand fetch** (no auto network call on open).

- Manage Accounts splits into **Linked** (today's list + Unlink) and
  **Available** (institution accounts with no current link).
- A **"Check for new accounts"** button calls `/accounts/get`
  (`api.getAccounts(accessToken:)`), diffs the result against existing
  `plaid_account_link` rows, and lists the unlinked ones under Available.
- Each Available row → **Link** → reuse the mapping flow (create-new default /
  link-to-existing). Re-linking an account you'd unlinked re-attaches to its
  existing Cedar account, so history reconnects.
- New use case `LinkPlaidAccountUseCase` (single Plaid account → one
  `plaid_account_link`, optionally creating the Cedar account) — or a 1-item
  call into `SavePlaidAccountMappingUseCase`. Coordinator holds the fetched
  Available list per connection; clears it on link / unlink / refresh.

### B. Connect entry point on Accounts (split)

Decided: **split** — visible entry on Accounts, plumbing stays in Settings.

- **Accounts screen** — "Connect a bank" entry (drives
  `BankSyncCoordinator.startFirstTimeSetup()` / `startConnectAnother()`), plus a
  per-account "synced · {institution}" badge resolved via link → connection.
- **Settings** — unchanged: BYOK credentials, institution rows (Sync / Reconcile
  / Manage Accounts / Disconnect), sync diagnostics.

**Prerequisite.** `BankSyncCoordinator` is currently owned by
`SettingsViewModel`. To let Accounts drive the same flow without a second
instance, promote it to a **container-owned shared** instance that both
`SettingsViewModel` and `AccountsViewModel` read. The Link/credentials/mapping
sheets it presents must then be hostable from the Accounts screen too (or a
shared host).

### Suggested build order

1. Promote `BankSyncCoordinator` to a shared container-owned instance (refactor;
   no behaviour change). 
2. Accounts: "Connect a bank" entry + per-account "synced · {bank}" badge (B).
3. Manage Accounts: Linked/Available split + "Check for new accounts" + Link (A).

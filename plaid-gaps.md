# Plaid Integration — Gaps & Fixes (ephemeral working spec)

Found while verifying the sandbox sync end-to-end via the debug API. Delete
once the tracked fixes land. Severity: 🔴 correctness · 🟡 UX · ⚪ minor.

## 1. 🔴 Net worth counts debts as assets — FIX NOW

**Symptom.** Sandbox net worth reported **$213,535 with $0 liabilities**; the
$56k mortgage, $65k student loan, and both credit-card balances are summed as
positive assets.

**Root cause.** The app's ledger is **sign-based and type-agnostic**
(`AccountsViewModel`: positive live balance = asset, negative = liability). The
Plaid importer violates this: (a) credit-account transactions *keep* Plaid's
sign so the balance grows *positive* as you spend; (b) post-sync reconciliation
targets `+plaidBalance`; (c) Plaid `loan` accounts fall through to `.chequing`.
So debt accounts end up positive and read as assets — in net worth *and* the
Accounts composition strip.

**Fix.** Make debt accounts carry a **negative** live balance, consistent with
the rest of the app. No change to `GetNetWorth` (already sums signed balances):
- `PlaidSyncEngine.signedAmount`: always negate Plaid's amount (drop the credit
  special-case). A card charge then drives the balance more negative (more
  owed); a payment raises it toward zero.
- `reconcileNewAccountBalance`: target `-plaidBalance` for `.credit` accounts.
- Map Plaid `loan` → `.credit` so mortgages/student loans group as liabilities
  and go negative. (`AccountGroup` has no dedicated loan bucket; "Credit" is the
  closest liability group — acceptable.)
- Seed the mapping's opening balance with the signed value too (covers the
  sync-failed path).

## 2. ⚪ Float noise in money — FIX NOW

**Symptom.** Balances like `23631.98050000000512`.

**Root cause.** `PlaidAccountMappingViewModel` seeds opening balance via
`Decimal(Double)`, which carries binary-float error into an exact `Decimal`.

**Fix.** Convert through the Double's shortest round-trippable string:
`Decimal(string: String(d))`. (Keeps full precision for >2dp investment
balances, unlike the `%.2f` trick used elsewhere.)

## 3. 🟡 No per-account unlink / remap — DONE (unlink)

Only whole-institution **Disconnect** existed (`DeletePlaidConnectionUseCase`
drops the connection + all links). A user couldn't stop syncing one account
without nuking the institution and re-Linking.

**Shipped.** `UnlinkPlaidAccountUseCase` deletes a single `plaid_account_link`;
the mapped Cedar account and its already-imported history are preserved and
become manual (mirrors Disconnect's keep-transactions rule). Surfaced as a
"Manage Accounts" disclosure on each Bank Sync connection card — expands to a
list of linked accounts (Plaid name → Cedar account) each with an **Unlink**
button + confirmation alert.

**Still deferred:** *remap* (point a link at a different Cedar account). Skipped
because already-imported transactions stay on the old account, which would
confuse more than it helps; unlink + re-Link-to-existing covers the need.

## 4. 🟡 Inter-account transfers double-count spending — DEFERRED

A credit-card payment imports as two transactions (outflow on checking + payment
on the card); neither is marked a transfer (`transferPairId` always nil). Net
worth is fine, but `GetSpendingOverTime` (sums all negatives) counts the checking
outflow as spending. The sign fix (#1) removes the *card-side* phantom; the
checking side remains.

**Approach (next):** request Plaid `personal_finance_category` (additive
migration) and auto-pair `CREDIT_CARD_PAYMENT`/`TRANSFER_*` across linked
accounts into a `transferPairId`, or flag them excluded from spending.

## 5. ⚪ Edit reconciliation — WORKING AS INTENDED (documented)

On re-sync: `added` is deduped by `plaidTransactionId` (no re-import); `modified`
overwrites only amount/date/merchant/isPending (category, note, tags, receipt are
preserved); `removed` is soft-deleted. **Sharp edge:** a user edit to
amount/date/merchant can be reverted if Plaid later modifies that transaction
(common on pending→posted). Acceptable default; revisit only if it bites.

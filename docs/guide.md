# Using Cedar

How the app works, for people using it and for AI agents helping them. For installing and first-time setup, see [`skills/cedar-setup/SKILL.md`](../skills/cedar-setup/SKILL.md).

## Where your data lives

Everything is in one SQLite file on your Mac, `cedar.sqlite`. There is no Cedar account. The optional ledger sync keeps an encrypted copy on a sync server (see `docs/sync.md`). Where the file is depends on how you installed Cedar:

- **TestFlight, or built in Xcode** (sandboxed): `~/Library/Containers/com.oceanchen.Cedar/Data/Library/Application Support/cedar.sqlite`
- **The unsigned DMG from GitHub**: `~/Library/Application Support/cedar.sqlite`

The first time a sandboxed build opens, macOS moves the file from the second place to the first. To back up, quit Cedar and copy that file. To start over, use **Settings → Data → Reset All Data**. See [`mac-distribution.md`](mac-distribution.md).

Plaid keys and bank connection tokens are not in that file. They live in your Keychain. Signed builds use iCloud Keychain, so the iPhone app can reuse them. Unsigned builds use this Mac's login keychain only.

## Screens

| Screen | What it's for |
| --- | --- |
| **Dashboard** | Net worth, its chart over time (1M to all time), budget progress, this month's top categories, and recent activity. |
| **Accounts** | Every account with its balance and in/out for the period. **Add Account** for manual accounts, **Connect Bank** for Plaid, **Sync Banks** to pull new transactions. Click an account for its history. |
| **Transactions** | The full ledger. Filter by date, category, or tag, or search merchants. Click a row to edit it. **+ New Transaction** in the toolbar adds one. |
| **Categories** | Spending and income by category for a period. **Rules** lives here too. |
| **Budgets** | Monthly, weekly, or custom-range limits per category, and the point where its bar turns amber (**Nearly spent at**). |
| **Settings** | Theme, display currency, week start, bank sync, CSV import/export, reset. |

On a budget's bar, the tick is today; past the limit, the tick marks the limit and the excess is red.

The iPhone app has the same data in four tabs: Dashboard, Accounts, Activity, Spending. Spending is the Mac's Budgets and Categories in one: each category once, with what's left of its budget if it has one. Settings is the gear on the Dashboard.

## Core ideas

**Balances are calculated, never typed in.** An account's balance is its opening balance plus every posted transaction. To fix a wrong balance, fix or add transactions, or change the opening balance in the account's edit sheet. Pending transactions show in lists but don't count until they post.

**Investment accounts linked through Plaid follow the market.** Their balance is the value Plaid reports each day, not a sum of transactions.

**Signs.** Money out is negative, money in is positive. A credit card with a balance owed shows as negative.

**One category, any number of tags.** A category says what a transaction was (Groceries, Rent) and drives budgets and reports. Tags are free-form labels for cutting across categories (Work trip, Reimbursable, Joint). Tags never change totals.

**Refunds net out.** A refund filed under the same category as the purchase reduces that category's total.

**Transfers aren't spending.** Moving money between your own accounts (paying a card, moving to savings) is a transfer: two linked rows, one out and one in. Transfers are left out of spending, income, and budgets. Cedar pairs most of them automatically after a sync. To pair two rows yourself, open one and choose **Mark as Transfer**.

**Currencies.** Each account has one currency. Totals convert into your display currency (Settings → Formats & Periods) using cached exchange rates. You can switch totals to per-currency instead.

## Categorizing automatically

New bank transactions are categorized in this order:

1. **Your rules** (Categories → Rules). A rule matches merchant text, for example "contains UBER EATS", and sets a category or tag. Rules win over everything else.
2. **Plaid's category**, mapped onto Cedar's built-in categories.

Anything Cedar categorized for you, or couldn't categorize, is flagged for review until you look at it. Changing a category by hand always sticks; later syncs and rules won't overwrite it.

## Bank sync

Bank sync is optional and uses your own Plaid account. See the README's [Bank sync](../README.md#bank-sync-bring-your-own-plaid-keys) section for setup and costs.

- **Connect Bank** (Accounts) or **Set Up Bank Sync** (Settings, first time) opens your bank's sign-in in a secure browser window. After you approve, Cedar asks how to map each bank account: create a new Cedar account or attach it to one you already track by hand.
- **Sync Banks** pulls new and changed transactions. Cedar only uses endpoints that are included in Plaid's per-bank subscription, so syncing never adds per-call charges.
- **Each bank login is one Plaid "Item."** The free Trial plan allows 10. Removing a connection does not give the slot back, so don't connect and remove banks to experiment.
- **Adding a new card at a bank you already connected:** use **Add a new account…** on that connection in Settings, not Connect Bank. That reuses the same Item. The new account shows the right balance right away, but its transactions can take a while to appear while Plaid backfills.
- If a bank's balance and Cedar's disagree, the account shows a notice. **Reconcile Balances** (Settings, on the connection) adjusts opening balances so Cedar lands on the bank's figures.

## CSV

**Settings → Data → Import CSV** brings in transactions from a bank export. **Export CSV** writes your ledger out. Both are Mac only for now.

## Common problems

| Problem | What to do |
| --- | --- |
| macOS says it can't verify the developer | System Settings → Privacy & Security → scroll down → **Open Anyway**. |
| Bank sync says the keys are invalid | Use the **Production** secret, not Sandbox. The Trial plan runs on Production. |
| A Chase (or other OAuth bank) sign-in fails | Plaid can take a little while to enable OAuth banks on a new Plaid account. Try again later. |
| Transactions missing after linking | The first sync can take a few minutes while Plaid backfills history. Sync again later. |
| A balance looks wrong | Check for a duplicate or a missed transfer pairing, then use Reconcile Balances on the connection. |
| Spending looks too high | A card payment or savings move may not be paired as a transfer. Mark it as one. |

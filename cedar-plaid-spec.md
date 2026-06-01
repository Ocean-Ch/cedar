# Cedar — Plaid BYOK Integration Spec

## Overview

Add opt-in bank sync to Cedar via Plaid, using a Bring Your Own Key (BYOK) model.
The user provides their own Plaid `client_id` and `secret` from a personal Plaid
developer account. All API calls are made directly from the macOS app to Plaid —
there is no Cedar backend server. Credentials are stored in iCloud Keychain.

Sync runs automatically on app launch and is also manually triggerable. Imported
transactions are run through Cedar's existing rule engine and flagged for review.

---

## Constraints & Principles

- **No Cedar server.** Every Plaid API call is made client-side from the macOS app.
- **BYOK only.** Cedar never holds Plaid credentials on behalf of users. Each user
  operates their own Plaid developer account (Trial plan, free, personal use).
- **Non-destructive.** Plaid sync never modifies or deletes existing manual
  transactions. It only inserts new ones.
- **Additive schema.** New tables are added; existing tables gain nullable columns
  only. No existing columns are changed or removed.
- **Plaid Link via WKWebView.** Plaid's Link flow (bank selection + OAuth/credential
  entry) is presented in an embedded WKWebView sheet inside the app.
- **iCloud Keychain for all secrets.** `client_id`, `secret`, and all
  `access_token`s are stored in iCloud Keychain, never in the SQLite database or
  UserDefaults.

---

## Architecture

```
User's Mac
├── Cedar.app
│   ├── PlaidKeychainService       — read/write credentials + tokens
│   ├── PlaidAPIClient             — direct HTTPS calls to api.plaid.com
│   ├── PlaidLinkWebView           — WKWebView hosting Plaid Link JS
│   ├── PlaidSyncEngine            — orchestrates sync, deduplication, rule application
│   └── PlaidAccountMapper         — maps Plaid account IDs → Cedar account IDs
│
└── iCloud Keychain
    ├── plaid.client_id
    ├── plaid.secret
    └── plaid.access_token.<institution_id>   (one per connected institution)

SQLite (GRDB)
├── plaid_connection               — one row per connected institution
├── plaid_account_link             — maps Plaid account_id → Cedar account.id
└── transaction                    — gains plaidTransactionId + importSource columns
```

---

## Schema Changes

### New table: `plaid_connection`

One row per institution the user has connected through Plaid Link.

```swift
try db.create(table: "plaid_connection") { t in
    t.column("id", .text).primaryKey()                    // UUID, Cedar-generated
    t.column("createdAt", .datetime).notNull()
    t.column("institutionId", .text).notNull()            // Plaid institution_id, e.g. "ins_56"
    t.column("institutionName", .text).notNull()          // e.g. "TD Canada Trust"
    t.column("keychainTag", .text).notNull().unique()     // key used to look up access_token in Keychain
    t.column("cursor", .text)                             // Plaid transactions sync cursor (nullable until first sync)
    t.column("lastSyncedAt", .datetime)
    t.column("syncStatus", .text).notNull()               // enum: "idle" | "syncing" | "error"
    t.column("lastErrorMessage", .text)                   // human-readable, shown in UI on error
}
```

### New table: `plaid_account_link`

Maps a Plaid `account_id` to a Cedar `account.id`. Created during account mapping
after Link completes.

```swift
try db.create(table: "plaid_account_link") { t in
    t.column("id", .text).primaryKey()
    t.column("createdAt", .datetime).notNull()
    t.column("plaidAccountId", .text).notNull().unique()  // Plaid's account_id
    t.column("plaidConnectionId", .text).notNull()        // FK → plaid_connection.id
    t.column("cedarAccountId", .text).notNull()           // FK → account.id
    t.column("plaidAccountName", .text).notNull()         // Plaid's reported name, for display
    t.column("plaidAccountType", .text).notNull()         // "depository" | "credit" | "investment" etc.
    t.column("plaidAccountSubtype", .text).notNull()      // "checking" | "savings" | "credit card" etc.
}
```

### Modified table: `transaction`

Add two nullable columns via migration:

```swift
try db.alter(table: "transaction") { t in
    t.add(column: "plaidTransactionId", .text)   // Plaid's transaction_id; NULL for manual entries
    t.add(column: "importSource", .text)          // NULL (manual) | "plaid"
}
// Add unique index to prevent duplicate imports
try db.create(
    index: "transaction_plaidTransactionId",
    on: "transaction",
    columns: ["plaidTransactionId"],
    unique: true,
    ifNotExists: true
)
```

> **Note:** `isPending` already exists on `transaction` — Plaid's pending flag maps
> directly to this column. No change needed.

---

## Keychain Storage

All secrets use `kSecClassGenericPassword` with the following key scheme:

| Item | Keychain account key | Notes |
|------|----------------------|-------|
| Plaid client_id | `cedar.plaid.client_id` | Shared across all connections |
| Plaid secret | `cedar.plaid.secret` | Shared across all connections |
| Access token (per institution) | `cedar.plaid.token.<plaid_connection.id>` | One per connected institution |

Use `kSecAttrSynchronizable = true` on all items so they sync across the user's
devices via iCloud Keychain.

---

## Plaid API Calls Required

Cedar makes these Plaid API calls directly. All requests include
`client_id` and `secret` from Keychain in the request body (Plaid's standard auth
pattern — these go in the JSON body, not headers).

Base URL: `https://production.plaid.com` (or `https://sandbox.plaid.com` for dev)

### 1. Create Link Token
`POST /link/token/create`

Called immediately before presenting the WKWebView Link flow. Generates a
short-lived token that initializes the Plaid Link UI.

```json
{
  "client_id": "<from keychain>",
  "secret": "<from keychain>",
  "client_name": "Cedar",
  "country_codes": ["CA", "US"],
  "language": "en",
  "user": { "client_user_id": "<cedar-device-uuid>" },
  "products": ["transactions"]
}
```

Returns: `link_token` (short-lived, used to initialize Link JS)

### 2. Exchange Public Token
`POST /item/public_token/exchange`

Called immediately after Link succeeds and returns a `public_token` from the
WKWebView callback. Exchanges it for a permanent `access_token`.

```json
{
  "client_id": "<from keychain>",
  "secret": "<from keychain>",
  "public_token": "<from Link callback>"
}
```

Returns: `access_token`, `item_id`

Store `access_token` in Keychain. Store `item_id` in `plaid_connection.institutionId`
(alongside the human-readable institution name returned by Link).

### 3. Get Accounts
`POST /accounts/get`

Called once after token exchange to fetch the list of bank accounts under the
newly connected institution. Used to drive the account mapping UI.

```json
{
  "client_id": "<from keychain>",
  "secret": "<from keychain>",
  "access_token": "<from keychain>"
}
```

Returns: array of accounts with `account_id`, `name`, `type`, `subtype`,
`balances.current`

### 4. Sync Transactions (cursor-based)
`POST /transactions/sync`

The primary sync call. Uses a cursor for incremental fetching — only returns
transactions added/modified/removed since the last sync. On first sync, cursor
is omitted and Plaid returns up to ~24 months of history.

```json
{
  "client_id": "<from keychain>",
  "secret": "<from keychain>",
  "access_token": "<from keychain>",
  "cursor": "<plaid_connection.cursor or omit if null>",
  "count": 100
}
```

Returns: `added[]`, `modified[]`, `removed[]`, `next_cursor`, `has_more`

Persist `next_cursor` to `plaid_connection.cursor` after each page. If
`has_more` is true, call again with the new cursor until `has_more` is false.

---

## Plaid Link — WKWebView Integration

Plaid Link is a JavaScript widget. On macOS there is no native Swift SDK, so
it runs inside a `WKWebView` using a locally-bundled HTML page.

### HTML host page

Bundle a file `PlaidLink.html` in the app target:

```html
<!DOCTYPE html>
<html>
<body>
<script src="https://cdn.plaid.com/link/v2/stable/link-initialize.js"></script>
<script>
  const handler = Plaid.create({
    token: LINK_TOKEN_PLACEHOLDER,
    onSuccess: (public_token, metadata) => {
      window.webkit.messageHandlers.plaidSuccess.postMessage({
        public_token,
        institution: metadata.institution
      });
    },
    onExit: (err, metadata) => {
      window.webkit.messageHandlers.plaidExit.postMessage({
        error: err,
        metadata
      });
    }
  });
  handler.open();
</script>
</body>
</html>
```

Before loading, replace `LINK_TOKEN_PLACEHOLDER` with the actual link token from
step 1. Do not hardcode the token in the bundled file.

### WKWebView setup in Swift

- Add `WKScriptMessageHandler` for message names `plaidSuccess` and `plaidExit`
- Present the WKWebView in a `.sheet` modal, sized ~480×640pt
- On `plaidSuccess`: dismiss the sheet, call `/item/public_token/exchange`,
  then proceed to account mapping flow
- On `plaidExit`: dismiss the sheet; if `error` is non-null, show an error banner
- The WKWebView must allow navigation to bank OAuth redirect URLs — add a
  `WKNavigationDelegate` that permits all navigation during the Link flow

---

## User Flows

### Flow A — First-time Plaid setup (Settings → Bank Sync)

```
Settings → "Bank Sync" section
  └─ State: not configured
       Shows: description + "Set Up Bank Sync" button

→ Tap "Set Up Bank Sync"
  └─ Sheet: "Enter Plaid Credentials"
       Fields: Client ID (text), Secret (secure text)
       Helper text: "Get these from dashboard.plaid.com → Team Settings"
       Link: opens dashboard.plaid.com in browser
       Button: "Save & Connect"

→ Tap "Save & Connect"
  1. Validate fields non-empty
  2. Save client_id + secret to iCloud Keychain
  3. Call /link/token/create
  4. Present PlaidLinkWebView sheet

→ User completes Link (selects bank, authenticates)
  5. Receive public_token from WKWebView callback
  6. Call /item/public_token/exchange → store access_token in Keychain
  7. Call /accounts/get → fetch account list
  8. Dismiss Link sheet
  9. Present Account Mapping sheet (Flow B)

→ Account Mapping complete
  10. Trigger initial transaction sync (Flow C)
  11. Return to Settings, show connected institution with last synced time
```

### Flow B — Account Mapping sheet

Shown once per institution, immediately after Link completes.

```
Sheet: "Map Your Accounts"
  Header: "<Institution Name> — we found N accounts"

  For each Plaid account:
  ┌─────────────────────────────────────────────────────┐
  │ [bank icon]  TD Chequing ····· $2,341.00            │
  │              depository · checking                   │
  │                                                     │
  │  ○ Create new Cedar account                         │
  │  ○ Link to existing:  [Picker: existing accounts]   │
  └─────────────────────────────────────────────────────┘

  Button: "Confirm"  (disabled until all accounts have a selection)
```

On confirm:
- For "Create new": insert a row into `account` with name/type/currency derived
  from Plaid data, openingBalance = "0"
- For "Link to existing": use the selected existing account ID
- Insert a row into `plaid_account_link` for each account either way

### Flow C — Sync Engine

Runs on: app launch (if any `plaid_connection` exists) + manual "Sync Now" tap.

For each row in `plaid_connection`:

```
1. Set syncStatus = "syncing", clear lastErrorMessage
2. Read access_token from Keychain using keychainTag
3. Loop:
   a. POST /transactions/sync with cursor (or omit if null)
   b. Process added[], modified[], removed[] (see Sync Logic below)
   c. Save next_cursor to plaid_connection.cursor
   d. If has_more → continue loop; else break
4. Set syncStatus = "idle", lastSyncedAt = now()
5. On any error: set syncStatus = "error", lastErrorMessage = error description
```

#### Sync Logic — added transactions

For each transaction in `added[]`:

1. Look up `cedarAccountId` via `plaid_account_link` where
   `plaidAccountId = transaction.account_id`
2. Skip if no mapping found (account not mapped)
3. Check for existing row in `transaction` where
   `plaidTransactionId = transaction.transaction_id` → skip if exists (dedup)
4. Map Plaid fields to Cedar fields:

| Plaid field | Cedar field | Notes |
|-------------|-------------|-------|
| `transaction_id` | `plaidTransactionId` | |
| `amount` | `amount` | Plaid amounts: positive = debit, negative = credit. Negate if credit account type. Store as Decimal string. |
| `date` or `authorized_date` | `date` | Prefer `authorized_date` if non-null |
| `merchant_name` or `name` | `merchant` | Prefer `merchant_name`; fall back to `name` |
| `pending` | `isPending` | Direct map |
| `"plaid"` | `importSource` | Hardcoded |
| new UUID | `id` | Cedar-generated |
| now() | `createdAt` | |

5. Run Cedar's existing rule engine on the new transaction (same as manual entry)
6. Insert transaction

#### Sync Logic — modified transactions

For each transaction in `modified[]`:

1. Find existing `transaction` row by `plaidTransactionId`
2. If not found: treat as new (insert via added logic above)
3. If found: update only `amount`, `date`, `merchant`, `isPending`
   — do not overwrite `categoryId`, `note`, `receiptImagePath`, or any
   user-edited fields

#### Sync Logic — removed transactions

For each transaction in `removed[]`:

1. Find existing `transaction` row by `plaidTransactionId`
2. If found: **do not delete**. Set `isPending = false` and append a note:
   `"[Removed by bank]"` to the `note` field
3. Never hard-delete a synced transaction — the user may have categorized it

---

## Settings UI — Bank Sync Section

Location: Cedar's existing Settings view, new "Bank Sync" section.

### Not configured state
```
Bank Sync
─────────────────────────────────────
Set up automatic transaction import
using your own Plaid developer account.
No subscription required.

[Set Up Bank Sync]
```

### Configured — per connection row
```
Bank Sync
─────────────────────────────────────
● TD Canada Trust
  Last synced: 2 minutes ago
  4 accounts linked
  [Sync Now]  [Manage]  [Disconnect]

[+ Connect Another Institution]
```

### Manage sheet (per connection)
Shows list of mapped accounts with name, Cedar account it maps to, and a
"Remap" option per account. No other editable fields.

### Disconnect flow
1. Confirm alert: "Disconnect TD Canada Trust? Your existing transactions will
   not be deleted."
2. On confirm:
   - Delete `plaid_connection` row
   - Delete all `plaid_account_link` rows for this connection
   - Delete access_token from Keychain
   - Leave all `transaction` rows untouched (importSource = "plaid" remains
     as a record, but no future syncs will occur)

---

## Review Queue (Transaction List Integration)

Transactions imported via Plaid that have been auto-categorized by rules are
flagged for review. Implement this as a filter state, not a separate table.

**Filter logic:** transactions where `importSource = "plaid"` AND a new boolean
column `needsReview`:

```swift
// Add to transaction table via migration
t.add(column: "needsReview", .boolean).notNull().defaults(to: false)
```

Set `needsReview = true` on every Plaid-imported transaction at insert time,
regardless of whether a rule matched.

In the transaction list, add a "Review" filter chip/tab. Tapping a transaction
and confirming its category (or leaving it as-is and tapping "Done") sets
`needsReview = false`.

---

## Error States

| Scenario | Behaviour |
|----------|-----------|
| Invalid credentials (401 from Plaid) | Show inline error in credentials sheet: "Invalid Client ID or Secret" |
| ITEM_LOGIN_REQUIRED (bank re-auth needed) | Set syncStatus = "error" with message "Re-authentication required". Show banner in main UI with "Fix" button that re-launches Link in update mode for that item |
| Network offline | Skip sync silently on launch; show "Offline" badge on sync status if user taps Sync Now manually |
| Plaid rate limit (429) | Retry after 60s, max 3 retries; then set error state |
| Account not in mapping | Skip transactions for that account_id; log to console |
| Token exchange failure | Show error sheet with message from Plaid's `error_message` field |

---

## Migration

This is a new feature branch. Schema changes are applied as a new GRDB migration
version. Existing users see no changes until they opt into Bank Sync via Settings.

Migration adds:
1. `plaid_connection` table (new)
2. `plaid_account_link` table (new)
3. `plaidTransactionId` column on `transaction` (nullable, default null)
4. `importSource` column on `transaction` (nullable, default null)
5. `needsReview` column on `transaction` (boolean, default false)
6. Unique index on `transaction.plaidTransactionId`

---

## Out of Scope (Future)

- Investment account sync (Plaid Investments product)
- Automatic balance reconciliation against Plaid's reported balance
- Multi-user / shared vault scenarios
- Webhook-based real-time sync (requires a server; not possible in BYOK model)
- Sandbox mode toggle in UI (developer-only; use scheme environment variable)

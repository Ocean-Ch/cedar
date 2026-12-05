# Design — Keeping the Mac and the iPhone in step

> **Status: proposal, awaiting review. Nothing here is built.** It describes
> how Cedar on a Mac and Cedar on an iPhone would share one ledger without a
> server of ours. Re-check the facts against the source before building: the
> schema it describes is as of migration `012_InvestmentValues`.

## The problem

Each device keeps its own `cedar.sqlite`. The only thing the two share today is
the Plaid access tokens, which live in the iCloud Keychain (see
`Config/Cedar.entitlements`). That is why the phone can offer "Recover a
previous connection" but knows nothing else.

In December 2026 the two ledgers had drifted apart completely. The phone had
linked one bank back in September and kept pulling that bank's transactions
into its own copy. It had:

- one bank of four, and three accounts of fifteen;
- none of the rules, hand-picked categories, tags, budgets or hand-made
  transfer pairs;
- wrong opening balances. History arrived after the post-link reconcile, which
  is the same "empty ledger while Plaid backfills" behaviour seen on update-mode
  relinks.

A one-off copy of the Mac's database onto the phone (`xcrun devicectl device
copy to`) made the two identical. They then drift again with every edit.

## Requirements

- **Each device fetches from Plaid on its own.** The phone has to stay current
  while the Mac is asleep or shut. A design where one device owns Plaid and
  the other mirrors it was considered and rejected.
- **Your edits travel. Bank data doesn't have to.** Both devices can already
  rebuild bank data from Plaid. What gets lost is what *you* decided:
  categories, rules, transfers, tags, budgets, account names, review state.
- **No server of ours, no new bill.** Plaid stays on the free Trial plan. Only
  `/transactions/sync`, `/accounts/get` and the Investments Holdings
  subscription are used. Never `/transactions/refresh` or
  `/accounts/balance/get`.
- **Local-first stays true.** Each device works fully offline, and sync is a
  background exchange.
- **The architecture rules hold.** GRDB only in `Repositories/GRDB/` and
  `Database/`, migrations immutable, `Decimal` for money, no use case calls
  another, and no `async` on use cases or repository protocols.

## Transport: CloudKit, through `CKSyncEngine`

| Option | Verdict |
|---|---|
| **CloudKit private database + `CKSyncEngine`** | **Recommended.** Free, lives in your own iCloud (end-to-end encrypted with Advanced Data Protection), and Apple keeps no copy we control. `CKSyncEngine` (macOS 14 / iOS 17, below our 15 / 18 targets) handles scheduling, push-triggered fetches, batching, retries and change tokens. We supply the rows. |
| `SQLiteData` (Point-Free, GRDB + CloudKit) | Close in spirit, but it wants its own `@Table` model layer and owns the schema. Adopting it is a storage rewrite, not an addition. |
| Core Data + `NSPersistentCloudKitContainer` | Same objection, plus a second persistence stack. |
| The SQLite file in iCloud Drive | Unsafe. SQLite files corrupt under file-level sync, and two writers clobber each other. |
| Our own server / Cloudflare | Breaks "no server of ours" and is a running cost. See `docs/explorations/web-access.md`. |

The paid developer account makes CloudKit available now. It needs:

- the iCloud capability with a container (`iCloud.com.oceanchen.Cedar`) on both
  targets;
- `aps-environment` for the silent pushes `CKSyncEngine` uses to fetch
  promptly.

**To verify before building:** that the Developer ID–signed DMG build can use
CloudKit. It needs a provisioning profile, which Xcode already attaches
because of the keychain entitlement. If it can't, the Mac app moves to App
Store / TestFlight distribution first.

## What syncs

Every table falls into one of three groups.

| Table | Group | Notes |
|---|---|---|
| `category` | **Synced** | System categories have fixed seeded UUIDs, so they already match across devices. |
| `rule` | **Synced** | Condition and action JSON hold category, tag and account UUIDs, which are global. |
| `tag` | **Synced** | |
| `budget` | **Synced** | |
| `account` | **Synced** | Name, type, currency, `openingBalance`. |
| `asset`, `liability` | **Synced** | |
| `plaid_connection` | **Synced, partly** | Identity only: `id`, `institutionId`, `institutionName`, `keychainTag`, `createdAt`. `cursor`, `syncStatus`, `lastSyncedAt` and `lastErrorMessage` stay per-device: each device has its own place in Plaid's feed. |
| `plaid_account_link` | **Synced, partly** | The mapping (`plaidAccountId` → `cedarAccountId`, Plaid name/type/subtype). `lastKnownBalance` / `lastBalanceSyncAt` stay per-device. |
| `transaction`, hand-entered or CSV | **Synced, whole row** | Only the user can recreate these. |
| `transaction`, from Plaid | **Bank fields fetched; your edits synced** | See "Plaid transactions" below. |
| `transaction_tag` | **Synced** | Travels inside the transaction's record as a list of tag ids, not as its own records. |
| `account_value_snapshot` | **Synced** | Derived, but it is history: a device that starts recording today can't recreate last month's brokerage values. Append-only, keyed by `(accountId, date)`. |
| `investment_holding` | Per-device | Today's positions, refetched on every sync. |
| `exchange_rate` | Per-device | A cache. |
| `grdb_migrations` | Per-device | See "Schema versions" below. |

### Plaid transactions

Both devices import the same bank row from Plaid. Sending the bank fields
(`amount`, `date`, `merchant`, `isPending`, `plaidCategory`) through iCloud as
well would only create conflicts over facts the bank already settles. So for
a Plaid row, the synced record is an **overlay** of your decisions, keyed by
the Plaid transaction:

- `categoryId` when `categorySource` is `manual`, plus that source;
- `transferPairId` when `transferSource` is `manual`, plus that source;
- tag ids and `note`;
- `reviewed`: you cleared it from the review queue (`needsReview = false` by
  hand, i.e. "Mark as Seen").

Auto results are **not** synced: `rule`, `plaid` and `llm` categories, and
`auto` transfer pairs. Each device derives them from the same inputs: the
synced rules, the Plaid category map, and the pairing pass in
`PlaidSyncEngine`. This keeps the overlay small and means the pairing and
categorization code needs no changes.

A device applies an overlay whenever both sides exist: when the overlay
arrives, and when Plaid later delivers the row it belongs to. An overlay that
arrives first waits for its row, which is the usual order on a device that
hasn't synced Plaid yet.

## Identity: making two devices agree on "the same row"

Records are named by stable keys, never by row position.

- **Rows you create** (accounts, categories, rules, tags, budgets, manual
  transactions) already have UUIDs. A UUID made on either device is valid on
  the other, so the CloudKit record name is the table plus the UUID.
- **Plaid transactions** are the hard case. Today each device gives its import
  a random UUID, and pending → posted *changes* `plaidTransactionId` (the
  `added` path moves the row onto the posted id, see
  `PlaidSyncEngine.applyPage`). The overlay key is the **root Plaid id**:
  - the id the row was first seen under; or
  - for a posted row first seen already posted, its `pending_transaction_id`
    when Plaid gives one.

  Both devices reach the same root whichever order they saw the pending and
  posted versions in. That needs one new column, `plaidRootId`, in a new
  migration, filled from `plaidTransactionId` for existing rows.

  Fallback: some banks don't link pending to posted. Then an overlay whose root
  isn't found locally is also matched on the *current* `plaidTransactionId`.
  By the time a row posts, both devices hold the posted id.
- **New Plaid rows get deterministic UUIDs**: a version-5 UUID of the root id.
  Two devices importing the same transaction then create the same row id, so
  any future feature that refers to a transaction by UUID works across devices
  without a lookup.
- **Transfer pairs** need nothing extra. `transferPairId` is a shared group id
  stored on both legs, so it travels as data.

## Conflicts and deletes

- **One person, two devices.** True conflicts are rare: the same field edited
  on both devices while one was offline. Resolution is **record-level
  last-writer-wins on `updatedAt`**, which migration 011 already keeps on
  every user table through triggers. When CloudKit reports a server-side change
  (`serverRecordChanged`), the newer `updatedAt` wins and the loser is dropped
  without asking. This can be revisited per field if it ever bites.
- **Deletes** are CloudKit record deletions, which `CKSyncEngine` turns into
  deletion events on the other device. Cascades run there through the same
  code as local deletes: an account delete takes its links, snapshots and
  transactions. A deleted Plaid row (bank `removed`) is not a sync event. Each
  device hears about it from Plaid and drops its overlay with it.
- **Disconnecting a bank** calls Plaid's `/item/remove`. That kills the token
  for both devices, so the connection's deletion has to sync too. Otherwise
  the other device keeps a connection that only errors.

## Capturing changes without touching the use cases

The use cases stay synchronous and unaware of sync.

1. **Outbox triggers** (a new migration). `AFTER INSERT/UPDATE/DELETE` triggers
   on each synced table append `(table, key, op, at)` to a `sync_outbox`
   table. Writes are captured however they happen: through use cases, the
   Plaid engine, the debug API and MCP agent, or a hand-run SQL fix. Hand-run
   SQL fixes are how production data has been repaired before, so this
   matters.
2. **No echo.** Rows written *by* the sync engine must not re-enter the
   outbox. The writing connection registers a SQL function
   (`cedar_sync_applying()`, a GRDB custom function in `Database/`) that the
   triggers test in their `WHEN` clause.
3. **`Cedar/Sync/`** is new infrastructure, the same kind of thing as
   `Cedar/Plaid/`. It holds a `CloudSyncEngine`, the `CKSyncEngineDelegate`
   (async, like `PlaidSyncEngine.syncAll`), and a mapper between rows and
   `CKRecord`s. It talks to storage through a new
   `SyncStoreProtocol` in `Repositories/Protocols/`, implemented by
   `GRDBSyncStore`: drain the outbox, apply incoming records, look up overlays.
   CloudKit is imported only under `Sync/`, and GRDB only where it already is.
4. **Wiring** happens in `DependencyContainer`. Sync starts after launch, and
   the Settings screen gets an iCloud row with status and last-synced time.

## The Plaid cursor problem this exposes

When the sync finds a transaction for a Plaid account with no mapping, it
skips it and still advances the cursor, so that transaction is gone for good
(Re-import is the only way back). With two devices this becomes likely:

1. You map a new card on the Mac.
2. The phone runs its own Plaid sync before the mapping reaches it.

**Fix (part of phase 1):** a skipped transaction is parked in a per-device
`plaid_parked_transaction` table instead of dropped. It is replayed through
the normal `added` path when a link for its account appears, locally or
through sync. This also fixes the single-device version of the bug.

## Schema versions and stale builds

Two devices can run different builds, and an old build has corrupted
production data before. To prevent that:

- each record carries the writer's schema version (the latest migration id);
- a device that receives a record from a **newer** schema stops applying
  incoming records and shows "Update Cedar on this device to keep syncing";
- an older build never writes fields it doesn't know about over newer data.

## First run on a device

- **A new device with an empty ledger** fetches the zone and becomes a full
  copy, including the Plaid connection identities. That replaces "Recover a
  previous connection" (tokens are already in the Keychain) and removes the
  mapping and opening-balance steps that went wrong on the phone. Its Plaid
  cursors start empty. The first Plaid sync re-delivers history, which dedups
  on `plaidTransactionId` / `plaidRootId`, and the overlays attach to it.
- **Turning sync on with two non-empty ledgers** (today's situation) is a
  one-time choice: "Use this device's ledger for both". The other device
  discards its local copy and adopts the zone. Merging two independent
  ledgers row by row is not worth building for one user. After today's copy
  the two are identical anyway.

## Phases

1. **Shared ledger** (the useful part):
   - CloudKit capability and zone, the outbox, `Cedar/Sync/`;
   - syncing categories, rules, tags, budgets, accounts, connection identity,
     links, manual transactions, and Plaid overlays;
   - `plaidRootId` with deterministic UUIDs;
   - parked transactions;
   - the schema-version gate;
   - "Use this device's ledger" on first enable.
2. **History and polish**: `account_value_snapshot`, assets and liabilities, a
   sync status page with the last error, and "Reset this device from iCloud".
3. **Later, if needed**: per-field merge, or sync with a second person
   (CloudKit sharing).

Until phase 1 ships, re-running the database copy is the stopgap. It can be
scripted (snapshot with `sqlite3 .backup`, then `devicectl device copy to`
while Cedar is closed on the phone).

## Open questions

- Is syncing only *manual* categories right, or should rule-derived ones
  travel too? A device that imports a transaction before a new rule reaches it
  categorizes it differently until "Run categorization" is pressed.
- Should sync be always on, or a Settings toggle (off by default for people
  who only use one device)?
- Can the DMG build use CloudKit (see Transport)? If not, the Mac moves to
  TestFlight / App Store first.
- How much of the review queue should be shared? "Marked as seen" syncs. A
  brand-new row imported on both devices shows as new on both until it is
  seen on either.

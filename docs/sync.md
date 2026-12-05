# Design — Keeping the Mac and the iPhone in step

> **Status: phase 1 built** (migration `013_CloudSync`, `Cedar/Sync/`,
> Settings → iCloud). It describes how Cedar on a Mac and Cedar on an iPhone
> share one ledger without a server of ours. When this doc and the source
> disagree, the source wins.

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

Both are in `Config/Cedar.entitlements` and `Config/CedarMobile.entitlements`.
The container is registered on team BL28B363Z5 and assigned to the
`com.oceanchen.Cedar` App ID.

`com.apple.developer.icloud-container-environment` comes from the
`CEDAR_CLOUDKIT_ENV` build setting, which is **Production for every build**.
A debug Mac build run from Xcode and the TestFlight phone build then share
one database. Mock and sandbox runs stay apart by zone (see below), not by
environment. Because of this, the `CedarRow` record type has to be deployed
to the Production schema in the CloudKit Console once, after the first
development write creates it.

**Still to verify:** that the Developer ID–signed DMG build can use CloudKit.
It needs a provisioning profile, which Xcode already attaches because of the
keychain entitlement. If it can't, the Mac app moves to App Store /
TestFlight distribution first.

### Zones and records

- One private-database zone per Plaid environment: `Ledger-production`,
  `Ledger-mock` and `Ledger-sandbox` (`PlaidEnvironment.syncZoneName`). A demo
  run never mixes rows into the real ledger. In DEBUG builds,
  `CEDAR_SYNC_ZONE` (non-production only) and `CEDAR_DB_FILE` let two
  instances on one Mac act as two devices.
- **One record type, `CedarRow`**, named `<table>/<key>`. It has these fields:
  - `table`;
  - `payload`: JSON of column → value, holding the row's synced columns
    verbatim;
  - `modifiedAt`;
  - `schema`: the writer's latest migration id.

  Adding a column never needs a CloudKit schema change.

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
| `plaid_connection` | **Synced, partly** | `syncStatus`, `lastSyncedAt` and `lastErrorMessage` stay per-device. `cursor` travels but is applied only where the local one is empty. See "Plaid transactions". |
| `plaid_account_link` | **Synced, partly** | The mapping (`plaidAccountId` → `cedarAccountId`, Plaid name/type/subtype). `lastKnownBalance` / `lastBalanceSyncAt` stay per-device. |
| `transaction` | **Synced, whole row** | Manual, CSV and Plaid rows alike. See "Plaid transactions". |
| `transaction_tag` | **Synced** | Travels inside the transaction's record as a `__tags` field (comma-separated tag ids), not as its own records. |
| `account_value_snapshot` | **Synced** | Derived, but it is history: a device that starts recording today can't recreate last month's brokerage values. Keyed by `accountId|date`. |
| `investment_holding` | Per-device | Today's positions, refetched on every sync. |
| `exchange_rate` | Per-device | A cache. |
| `grdb_migrations` | Per-device | See "Schema versions" below. |

### Plaid transactions

The proposal synced only an *overlay* of your decisions on Plaid rows. What was
built syncs **whole rows**, including the bank fields and the auto results
(rule and Plaid categories, auto transfer pairs). Two reasons:

- **Adoption is exact.** A device that takes iCloud's ledger gets the same
  balances, pairs and review state at once. Nothing waits for its own Plaid
  backfill, which is the step that went wrong on the phone.
- **There is one path for every row.** The pairing and categorization code is
  unchanged, and nothing needs to match an overlay to a row that hasn't
  arrived yet.

Two devices still fetch the same bank rows. They don't fight over them,
because both create the **same row id** (see Identity). The second device's
import is then an update to a row it already has. Bank fields agree, so the
update triggers see no change and nothing is sent back.

**Cursors.** A device that adopts a connection through sync takes the
sender's Plaid cursor, because a NULL local cursor is filled from the record.
It continues the feed where the sender left off instead of re-delivering all
history, and so it can't resurrect rows the sender already saw removed. A
device that already has a cursor keeps its own.

## Identity: making two devices agree on "the same row"

Records are named by stable keys, never by row position.

- **Rows you create** (accounts, categories, rules, tags, budgets, manual
  transactions) already have UUIDs. A UUID made on either device is valid on
  the other, so the CloudKit record name is the table plus the UUID.
- **Plaid transactions** get deterministic ids, `StableID.plaidTransaction`.
  This is a version-5 UUID of the id Plaid first issued the row under:
  `pending_transaction_id` when Plaid gives one, else `transaction_id`. A
  device that saw the pending row and one that only saw the posted row land on
  the same UUID. No `plaidRootId` column was needed. Existing rows keep their
  random ids, which is fine because adoption copies them as they are.
- **Automatic pairs** get deterministic ids too:
  - transfer and reversal pairs use `StableID.transferPair`, made from the two
    leg ids in sorted order;
  - brokerage contribution legs and pairs use `StableID.contributionLeg` and
    `StableID.contributionPair`, keyed on the outflow.

  Two devices that run the same pass agree.
- **Collisions.** If two rows still claim the same unique key
  (`plaidTransactionId`, `plaidAccountId` or `keychainTag`), the smaller UUID
  wins on both devices. The loser is deleted there and in iCloud.
- **Transfer pairs** need nothing extra. `transferPairId` is a shared group id
  stored on both legs, so it travels as data.

## Conflicts and deletes

- **One person, two devices.** True conflicts are rare. Resolution is
  **record-level last-writer-wins**. A local change is stamped with its
  outbox time; a record carries `modifiedAt`. An incoming record older than a
  pending local change is not applied, and the local change goes up over it.
  CloudKit's `serverRecordChanged` takes the same path.
- **Deletes** are CloudKit record deletions. The receiving device deletes the
  row, and foreign keys cascade as they do locally. Records whose parent
  hasn't arrived (for example a snapshot before its account) are held in
  `sync_deferred` and retried after the next batch applies.
- **Deleted Plaid rows stay deleted.** Deleting a Plaid-imported row, for any
  reason other than the bank's `removed`, leaves a tombstone in
  `deleted_transaction`. A device whose Plaid feed is behind then won't
  re-import it. Plaid's `removed` path forgets the tombstone, because the bank
  withdrawing a row is not the user's choice.
- **Disconnecting a bank** calls Plaid's `/item/remove`. That kills the token
  for both devices, and the connection's deletion syncs like any other row.

## Capturing changes without touching the use cases

The use cases stay synchronous and unaware of sync.

1. **Outbox triggers** (migration 013). `AFTER INSERT/UPDATE/DELETE` triggers
   on each synced table upsert `(tableName, recordKey, changedAt)` into
   `sync_outbox`: one entry per row, however often it changed. Update
   triggers fire only when a synced column actually changed, so the Plaid
   sync's no-op saves don't flood iCloud. Every writer is covered: use cases,
   the Plaid engine, the debug API and MCP agent, and hand-run SQL.
   - **A later migration that adds a synced column must recreate that
     table's update trigger.**
2. **No echo.** While the sync engine writes received rows, it sets
   `sync_control.applying = 1`, and the triggers' `WHEN` clauses test it.
   `sync_control` is a plain table rather than a custom SQL function, so the
   triggers still work in the `sqlite3` shell.
3. **`Cedar/Sync/`** is new infrastructure, alongside `Cedar/Plaid/`:
   - `CloudSyncEngine` is an actor and the `CKSyncEngineDelegate`;
   - `CloudRecordMapper` converts between `SyncRecord` and `CKRecord`.

   They talk to storage through `SyncStoreProtocol`, implemented by
   `GRDBSyncStore`. CloudKit is imported only under `Sync/`, and GRDB only
   where it already is.
4. **Wiring.** `CloudSyncCoordinator` (`@Observable`) is created by
   `DependencyContainer`. The engine starts at launch when sync is on and
   fetches when the app comes to the foreground. A batch that changes rows
   makes both shells reload their view models. Settings → iCloud shows status
   and has the buttons.

## The Plaid cursor problem this exposes

When the sync finds a transaction for a Plaid account with no mapping, it
skips it and still advances the cursor, so that transaction is gone for good
(Re-import is the only way back). With two devices this becomes likely:

1. You map a new card on the Mac.
2. The phone runs its own Plaid sync before the mapping reaches it.

**Fix (built):** a skipped transaction is parked in a per-device
`plaid_parked_transaction` table instead of dropped. At the start of each
Plaid sync, parked rows whose account now has a link are replayed through the
normal `added` path. The link can come from a local mapping or from sync.
This also fixes the single-device version of the bug.

## Schema versions and stale builds

Two devices can run different builds, and an old build has corrupted
production data before. To prevent that:

- each record carries the writer's schema version (the latest migration id);
- a device that receives a record from a **newer** schema holds it in
  `sync_deferred` instead of applying it, and shows "Update Cedar on this
  device to keep syncing". After an update the held records apply;
- an older build never writes fields it doesn't know about over newer data.

## Turning sync on

Settings → iCloud offers two buttons, used once per device:

- **Start with This Device** uploads this device's whole ledger
  (`enqueueAll`). Use it on the device whose ledger is right, first.
- **Use iCloud's Ledger** empties this device's ledger and fetches iCloud's
  (`resetForAdoption`). It asks for confirmation first. Emptying the ledger
  never sends deletions. The Plaid tokens are already in the iCloud Keychain,
  and the cursors come with the connections, so the device carries on syncing
  its banks with no relink and no history backfill.

Merging two independent ledgers row by row is not built. For one user it
isn't worth it.

## Phases

1. **Shared ledger (built).** It includes:
   - the CloudKit capability and zones, the outbox and `Cedar/Sync/`;
   - whole-row sync of every ledger table, snapshots, assets and liabilities
     included;
   - deterministic ids for Plaid rows and automatic pairs;
   - tombstones and parked transactions;
   - the schema-version gate;
   - the two turn-on choices.
2. **Polish**:
   - a sync status page with history;
   - pruning old tombstones;
   - a "what's different" view before adopting.
3. **Later, if needed**: per-field merge, or sync with a second person
   (CloudKit sharing).

Until phase 1 ships, re-running the database copy is the stopgap. It can be
scripted (snapshot with `sqlite3 .backup`, then `devicectl device copy to`
while Cedar is closed on the phone).

## Open questions

- Can the DMG build use CloudKit (see Transport)? If not, the Mac moves to
  TestFlight / App Store first.
- Old tombstones are never pruned. They are tiny, but a cleanup after a year
  or so would be tidy.

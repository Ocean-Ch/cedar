# Design — Keeping the Mac and the iPhone in step

> **Status: phase 1 built.** Built so far:
> - migration `013_CloudSync`;
> - the sync client in `Cedar/Sync/`;
> - the Cloudflare Worker in `server/sync/`;
> - Settings → Sync.
>
> When this doc and the source disagree, the source wins.

## The problem

Each device keeps its own `cedar.sqlite`. Until this work, the only thing the
two shared was the Plaid access tokens, which live in the iCloud Keychain.

In December 2026 the two ledgers had drifted apart completely. The phone had
linked one bank back in September and kept pulling that bank's transactions
into its own copy. It had:

- one bank of four, and three accounts of fifteen;
- none of the rules, hand-picked categories, tags, budgets or hand-made
  transfer pairs;
- wrong opening balances, because history arrived after the post-link
  reconcile.

## Requirements

- **Each device fetches from Plaid on its own.** The phone has to stay current
  while the Mac is asleep or shut. A design where one device owns Plaid and
  the other mirrors it was considered and rejected.
- **Plaid stays on the free Trial plan.** Only `/transactions/sync`,
  `/accounts/get` and the Investments Holdings subscription are used. Never
  `/transactions/refresh` or `/accounts/balance/get`.
- **Local-first stays true.** Each device keeps a full SQLite ledger and works
  offline. Sync is a background exchange.
- **Free to run.** Whatever carries the sync must cost nothing at one
  person's scale.
- **The architecture rules hold.**
  - GRDB only in `Repositories/GRDB/` and `Database/`.
  - Migrations are immutable.
  - `Decimal` for money.
  - No use case calls another.
  - No `async` on use cases or repository protocols.

## Transport: a small server of our own, end-to-end encrypted

The first build used CloudKit's private database. It was dropped before
shipping, because the private database counts against the user's iCloud
storage. On the free 5 GB plan that storage was full, so every write failed
with `quotaExceeded`.

What replaced it is a **Cloudflare Worker over a D1 database**
(`server/sync/`). It costs nothing at this size. The Workers Free plan allows:

- 100,000 requests a day;
- 100,000 D1 rows written a day;
- 5 million D1 rows read a day;
- 5 GB of storage.

Cedar uses a few hundred requests and rows a day. A first upload writes about
10,000 rows, once. Storage is about 10 MB. The free plan takes no card, so
going over a limit fails with an error rather than a bill.

The server is a **dumb, encrypted mailbox**:

- **One secret per person.** It is 32 random bytes, kept in the iCloud
  Keychain (`SyncCredentialStore`, service `com.oceanchen.Cedar.Sync`). The
  Keychain doesn't count against iCloud storage, and it already carries the
  Plaid tokens between the devices. The item also holds the server's address,
  so the second device needs no setup. It is saved "after first unlock", so a
  timed sync works while the screen is locked.
- **Keys** (`SyncKeys`, HKDF-SHA256 from the secret):
  - an **auth token**: the first device's `/v1/claim` makes the server store
    its SHA-256, and every later request must carry it;
  - per ledger, an **id key**: the server stores each record under
    `HMAC(recordName)`, so it can't tell which table or row a record is;
  - per ledger, an **encryption key**: each record travels as AES-GCM
    ciphertext. The record's id is bound in as associated data, so the server
    can't swap two records.
- **What the server sees:** opaque ids, ciphertext, a `modifiedAt` per record,
  a deleted flag, and the ledger's name.

### Server API (`server/sync/src/index.ts`)

| Route | What it does |
|---|---|
| `POST /v1/claim` | The first caller's token becomes the server's owner; later calls must match. |
| `GET /v1/ledger?ledger=` | The ledger's current epoch, or null if it was never started. |
| `POST /v1/reset {ledger}` | Empties the ledger and starts a new epoch ("Start with This Device"). |
| `POST /v1/push {ledger, epoch, records}` | Up to 200 records. A record replaces the stored one only if its `modifiedAt` is at least as new. Returns the ids it took. |
| `GET /v1/pull?ledger=&epoch=&since=&limit=` | The ledger's records after feed position `since`, oldest first, 500 a page. |

- **The feed position** (`seq`) comes from a counter that only goes up, even
  across resets. It is taken in the same transaction as the writes, so "after
  N" never skips a row.
- **The epoch** changes when a device replaces the ledger. A device still on
  the old epoch gets `409 epoch`, and Settings offers "Use the Synced Ledger".
  It never mixes the two ledgers.

### Ledgers

There is one ledger per Plaid environment: `Ledger-production`, `Ledger-mock`
and `Ledger-sandbox` (`PlaidEnvironment.syncLedgerName`). A demo run never
mixes rows into the real ledger.

In DEBUG builds:
- `CEDAR_SYNC_LEDGER` and `CEDAR_DB_FILE` (non-production only) let two
  instances on one Mac act as two devices;
- `CEDAR_SYNC_URL` points a run at another server, such as `wrangler dev`.
  Such a run keeps its own Keychain item, so it never replaces the real key.

## What syncs

| Table | Group | Notes |
|---|---|---|
| `category`, `rule`, `tag`, `budget` | **Synced** | System categories have fixed seeded UUIDs. Rules hold global UUIDs. |
| `account`, `asset`, `liability` | **Synced** | |
| `plaid_connection` | **Synced, partly** | `syncStatus`, `lastSyncedAt` and `lastErrorMessage` stay per-device. `cursor` travels, but is applied only where the local one is empty. |
| `plaid_account_link` | **Synced, partly** | `lastKnownBalance` and `lastBalanceSyncAt` stay per-device. |
| `transaction` | **Synced, whole row** | Manual, CSV and Plaid rows alike. |
| `transaction_tag` | **Synced** | Travels inside the transaction's record, as a `__tags` field. |
| `account_value_snapshot` | **Synced** | History that a device can't rebuild later. Keyed by `accountId|date`. |
| `investment_holding` | Per-device | Today's positions, refetched on every sync. |
| `exchange_rate` | Per-device | A cache. |

### Plaid transactions

Whole rows sync, including the bank fields and the automatic results:
categories from rules and from Plaid, and automatic transfer pairs. Two
reasons:

- **Adoption is exact.** A device that takes the synced ledger gets the same
  balances, pairs and review state at once. Nothing waits for its own Plaid
  backfill, which is the step that went wrong on the phone.
- **There is one path for every row.** The pairing and categorization code is
  unchanged.

Both devices still fetch the same bank rows. They don't fight over them,
because both create the **same row id** (see Identity). The second import
then writes nothing new, so the update triggers see no change.

**Cursors.** A device that receives a connection through sync takes the
sender's Plaid cursor, because a NULL local cursor is filled from the record.
It carries on from the sender's place in the feed instead of re-importing all
history, and so it can't bring back rows the sender saw removed. A device
that already has a cursor keeps its own.

## Identity

- **Rows you create** already have UUIDs. A record is named
  `<table>/<key>`.
- **Plaid transactions** get deterministic ids (`StableID.plaidTransaction`):
  a version-5 UUID of the id Plaid first issued the row under. That is
  `pending_transaction_id` when Plaid gives one, else `transaction_id`. A
  device that saw the pending row and one that only saw the posted row land on
  the same UUID.
- **Automatic pairs** also get deterministic ids, so two devices that run the
  same pairing pass agree:
  - transfer and reversal pairs use `StableID.transferPair`, made from the two
    leg ids in sorted order;
  - brokerage contribution legs and pairs use `StableID.contributionLeg` and
    `StableID.contributionPair`.
- **Collisions.** If two rows still claim the same unique key
  (`plaidTransactionId`, `plaidAccountId` or `keychainTag`), the smaller UUID
  wins on both devices. The loser is deleted everywhere.

## Conflicts and deletes

- **Last writer wins, per record.** A local change is stamped with its outbox
  time. The server keeps the newer `modifiedAt` for each id. A device applying
  a pulled record skips it if a newer local change is pending: that change
  then goes up and wins. Deletions follow the same rule, so an edit made after
  a deletion survives it.
- **No double apply.** `sync_record_meta` remembers the version each record
  was last sent or received at. The server's echo of this device's own push
  is skipped.
- **Missing parents.** Records whose parent hasn't arrived (a snapshot before
  its account, say) wait in `sync_deferred`. They are retried after each
  batch and at the start of each sync.
- **Deleted Plaid rows stay deleted.** Deleting a Plaid-imported row, for any
  reason other than the bank's `removed`, leaves a tombstone in
  `deleted_transaction`. A device whose Plaid feed is behind won't re-import
  it.

## Capturing changes without touching the use cases

1. **Outbox triggers** (migration 013). `AFTER INSERT/UPDATE/DELETE` triggers
   on each synced table upsert `(tableName, recordKey, changedAt)` into
   `sync_outbox`.
   - Update triggers fire only when a synced column actually changed.
   - Every writer is covered: use cases, the Plaid engine, the debug API and
     MCP agent, and hand-run SQL.
   - **A later migration that adds a synced column must recreate that
     table's update trigger.**
2. **No echo.** While received rows are written, `sync_control.applying = 1`,
   and the triggers' `WHEN` clauses test it.
3. **`Cedar/Sync/`** holds the infrastructure:
   - `LedgerSyncEngine`, an actor that pushes the outbox and then pulls the
     feed;
   - `SyncKeys`;
   - `SyncCredentialStore`;
   - `SyncTransport`, with `HTTPSyncTransport` for the Worker. Tests use
     `InMemorySyncServer`, which follows the same rules.

   Storage goes through `SyncStoreProtocol`, implemented by `GRDBSyncStore`.
4. **When it syncs:**
   - 2 seconds after local changes settle;
   - every 5 minutes while the app runs;
   - when the app comes to the foreground;
   - on "Sync Now".

   A pull that changes rows makes both shells reload their view models.
   There are no pushes from the server: polling is plenty for one person.

## Parked transactions

Plaid transactions for an account with no mapping are parked in
`plaid_parked_transaction` instead of dropped. Before, they were lost once the
cursor moved past them. At the start of each Plaid sync, parked rows whose
account now has a link are replayed through the normal `added` path. The link
can come from a local mapping or from sync.

## Schema versions and stale builds

- Each record carries its writer's schema version (the latest migration id).
- A record from a **newer** schema is held in `sync_deferred` rather than
  half-applied. Settings shows "Update Cedar on this device". After an update,
  the held records apply.

## Turning sync on

Settings → Sync:

- **Start with This Device** (asks for the server address the first time):
  1. creates the secret and saves it, with the address, to the iCloud
     Keychain;
  2. claims the server;
  3. resets the ledger;
  4. uploads this device's whole ledger.
- **Use the Synced Ledger** finds the key in the iCloud Keychain. It then
  empties this device's ledger and pulls the synced one, after a
  confirmation. The Plaid tokens are already in the Keychain and the cursors
  come with the connections, so the device carries on syncing its banks with
  no relink.

Merging two independent ledgers row by row is not built. For one user it
isn't worth it.

## Running the server

See [`server/sync/README.md`](../server/sync/README.md):
- deploying to your own Cloudflare account;
- running it locally with `wrangler dev`;
- resetting it if the key is ever lost.

## Phases

1. **Shared ledger (built).**
2. **Polish:**
   - a sync history view;
   - pruning old tombstones, on the device and on the server;
   - a "what's different" view before adopting.

## Open questions

- Old tombstones are never pruned. They are tiny, but a cleanup after a year
  or so would be tidy.

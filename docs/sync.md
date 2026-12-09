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
(`server/sync/`). **One deployment serves everyone who uses Cedar**, at
`https://cedar-sync.ledger-e7a5sh.workers.dev`
(`PlaidEnvironment.sharedSyncServer`), so turning sync on needs no setup. It
costs nothing at the expected size (up to about 100 people). The Workers Free
plan allows:

- 100,000 requests a day;
- 100,000 D1 rows written a day;
- 5 million D1 rows read a day;
- 500 MB for one D1 database.

One person uses a few hundred requests and rows a day. A first upload writes
a few thousand rows, once, and a ledger takes a few MB. The free plan takes no
card, so going over a limit fails with an error rather than a bill.

The server is a **dumb, encrypted mailbox**:

- **One secret per person, and it is the account.** It is 32 random bytes, kept in the iCloud
  Keychain (`SyncCredentialStore`, service `com.oceanchen.Cedar.Sync`). The
  Keychain doesn't count against iCloud storage, and it already carries the
  Plaid tokens between the devices. The item also holds the server's address,
  so the second device needs no setup. It is saved "after first unlock", so a
  timed sync works while the screen is locked.
- **Keys** (`SyncKeys`, HKDF-SHA256 from the secret):
  - an **auth token**: the server files everything under the token's
    SHA-256, so each secret has its own space and a request only ever reaches
    the space of the token it carries. There are no sign-ups or passwords;
  - per ledger, an **id key**: the server stores each record under
    `HMAC(recordName)`, so it can't tell which table or row a record is;
  - per ledger, an **encryption key**: each record travels as AES-GCM
    ciphertext. The record's id is bound in as associated data, so the server
    can't swap two records.
- **What the server sees:** opaque ids, ciphertext, a `modifiedAt` per record,
  a deleted flag, the ledger's name, and a hash of the token.
- **Light guards** against filling the shared server (`src/index.ts`):
  - 25 MB of records per key; a push that would grow past it gets `413`, but
    deletions still go through;
  - about 300 requests a minute per key, and 5 new keys a minute per IP
    address (`429`);
  - at most 500 keys, and no growth once the database passes 450 MB (`507`).

  The engine reports each in Settings and keeps changes on the device.

### Server API (`server/sync/src/index.ts`)

| Route | What it does |
|---|---|
| `POST /v1/claim` | Gives the token's key its own space, or confirms it has one. |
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

- **Start with This Device**:
  1. creates the secret and saves it, with the server's address, to the
     iCloud Keychain;
  2. claims a space for the key on the server;
  3. resets the ledger;
  4. uploads this device's whole ledger.
- **Use the Synced Ledger** finds the key in the iCloud Keychain. It then
  empties this device's ledger and pulls the synced one, after a
  confirmation. The Plaid tokens are already in the Keychain and the cursors
  come with the connections, so the device carries on syncing its banks with
  no relink.

**Sync is off until someone turns it on.** A device that never turns it on
makes no sync requests and takes no space on the server. To make turning it on
one tap, the dashboard on both shells shows a `SyncOfferCard` while sync is
off (`CloudSyncCoordinator.offer`, checked at launch and on returning to the
foreground):

- **A device with a ledger and no sync key yet:** "Turn On Sync" does what
  Start with This Device does.
- **An empty device whose iCloud Keychain already brought a key**, while the
  server has that key's ledger: "Use It" takes the synced ledger. With nothing
  on the device, there is nothing to lose, so there's no confirmation.
- **A device with a ledger of its own whose iCloud Keychain brought a key**
  (a phone that was in use before the Mac turned sync on): "Use It" takes the
  synced ledger after a confirmation, since it replaces this device's.
- **An empty device without a key** is never offered a turn-on. It is
  probably a second device whose key hasn't arrived yet, and a new key there
  would replace the first device's. For the same reason, "Turn On Sync"
  checks for a key again when tapped and switches to the synced-ledger offer
  if one has arrived. If Cedar looks set up on another device (the iCloud
  Keychain holds a bank access token for this environment), it shows a hint
  instead: "Using Cedar on another device?", pointing at that device's
  dashboard or Settings → Sync. The hint has no button to accept. It looks
  for the key again every 20 seconds and turns into "Use It" once the key
  arrives. With no sign of another device it shows nothing, since it's most
  likely someone's first device.

"Not Now" and Turn Off hide the offer on that device for good. On the hint,
"Not Now" hides only the hint, so "Use It" still appears when the key arrives.
Settings → Sync keeps every option.

**Unsigned builds can't sync.** The iCloud Keychain needs the app's
`keychain-access-groups` entitlement, and an ad-hoc signed build (the default
from `scripts/build-release.sh` with no signing variables) can't carry it, so
every read is refused with `errSecMissingEntitlement` (-34018). The key could
already be in the user's iCloud Keychain and this build would never see it.
`SyncCredentialStore.isReachable` detects this. The dashboard then shows no
offer, and Settings → Sync explains that sync needs a signed copy instead of
showing buttons that can only fail. To check a build: `codesign -dvvv
Cedar.app` shows `Signature=adhoc` and no `TeamIdentifier`.

Merging two independent ledgers row by row is not built. For one user it
isn't worth it.

## Running the server

See [`server/sync/README.md`](../server/sync/README.md):
- how the shared deployment is set up, or deploying your own;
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

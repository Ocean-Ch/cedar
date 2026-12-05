# Cedar sync server

A Cloudflare Worker over a D1 database that keeps Cedar on your Mac and iPhone
in step. It only ever stores ciphertext: the key lives in your iCloud Keychain
and never reaches the server. Design: [`docs/sync.md`](../../docs/sync.md).

**One deployment serves everyone.** Cedar has its address built in
(`PlaidEnvironment.sharedSyncServer`). Each sync key gets its own space on it,
named by a hash of the key's token, so people need no account and no setup:
they turn sync on in Settings.

It runs on Cloudflare's free plan, which covers about 100 people. The free
plan takes no card, so going over a limit makes requests fail rather than cost
money. Light guards keep one key from filling it (see `src/index.ts`):
- 25 MB per key;
- about 300 requests a minute per key, and 5 new keys a minute per IP address;
- 500 keys at most, and no growth once the database passes 450 MB of the free
  plan's 500 MB.

## Deploy

The shared server lives in the maintainer's Cloudflare account. To deploy
changes to it, or to run your own copy, you need Node 18 or later and a free
Cloudflare account.

1. Install the tools and sign in to Cloudflare. Sign-in opens your browser,
   and Wrangler waits 2 minutes for you to approve it. These scopes are all it
   needs:

   ```bash
   cd server/sync && npm install && npx wrangler login --scopes account:read user:read workers:write workers_scripts:write d1:write
   ```

2. For a new copy only: create the database and copy the `database_id` it
   prints into `wrangler.jsonc`. A new account also needs a workers.dev
   subdomain, which you can pick under Workers & Pages in the dashboard.

   ```bash
   npx wrangler d1 create cedar-sync
   ```

3. Apply any new migrations, then deploy.

   ```bash
   npm run migrate:remote && npm run deploy
   ```

   The deploy prints the Worker's address. For your own copy, put it in
   `PlaidEnvironment.sharedSyncServer`, or point a DEBUG build at it with
   `CEDAR_SYNC_URL`.

## Run it locally

```bash
cd server/sync && npm run migrate:local && npm run dev
```

The server listens on `http://127.0.0.1:8787`. To point DEBUG builds of Cedar
at it, launch them with:
- `CEDAR_SYNC_URL=http://127.0.0.1:8787`;
- for a second instance on the same Mac, also `CEDAR_PLAID_ENV=mock`,
  `CEDAR_DB_FILE=<name>.sqlite`, `CEDAR_SYNC_LEDGER=<name>` and
  `CEDAR_DEBUG_API=<port>`.

Launch them with `open -n <Cedar.app> --env …`, not from a shell, so they run
in your login session and can reach the Keychain. Drive them with
`POST /actions/cloud-sync {mode}` and watch `GET /cloud-sync` on each debug
API.

## If a key is lost

If every one of a person's devices lost the key (their iCloud Keychain was
reset), they turn sync on again with **Start with This Device**. That makes a
new key and a new space; the old space can't be reached by anyone and only
takes room. To find such spaces, list when each last changed, then delete
the stale ones by `owner`:

```bash
npx wrangler d1 execute cedar-sync --remote --command "SELECT owner, ledger, COUNT(*), MAX(modifiedAt) FROM record GROUP BY owner, ledger"
```

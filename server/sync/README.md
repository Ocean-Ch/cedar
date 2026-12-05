# Cedar sync server

A Cloudflare Worker over a D1 database that keeps Cedar on your Mac and iPhone
in step. It only ever stores ciphertext: the key lives in your iCloud Keychain
and never reaches the server. Design: [`docs/sync.md`](../../docs/sync.md).

It runs on Cloudflare's free plan. One person's ledger uses a tiny fraction of
the daily limits. The free plan takes no card, so going over a limit makes
requests fail rather than cost money.

## Deploy to your Cloudflare account

You need Node 18 or later and a free Cloudflare account.

1. Install the tools and sign in to Cloudflare. Sign-in opens your browser.

   ```bash
   cd server/sync && npm install && npx wrangler login
   ```

2. Create the database. Copy the `database_id` it prints into
   `wrangler.jsonc`.

   ```bash
   npx wrangler d1 create cedar-sync
   ```

3. Create the tables, then deploy.

   ```bash
   npm run migrate:remote && npm run deploy
   ```

   The deploy prints the Worker's address, for example
   `https://cedar-sync.<you>.workers.dev`.

4. In Cedar on the device whose ledger you want to keep, open Settings →
   Sync, paste that address, and choose **Start with This Device**. On your
   other devices, choose **Use the Synced Ledger**. They find the address and
   the key in the iCloud Keychain.

The first device to connect claims the server. No other key can use it after
that.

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

## If the key is lost

If every device lost the key (the iCloud Keychain was reset), the server still
belongs to the old one. Release it and start again from one device with
**Start with This Device**:

```bash
npx wrangler d1 execute cedar-sync --remote --command "DELETE FROM meta WHERE key = 'auth'; DELETE FROM record; DELETE FROM ledger;"
```

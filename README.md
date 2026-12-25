# Cedar

A personal finance app for Mac and iPhone. Track accounts, transactions, budgets, and net worth. Your data stays in one SQLite file on your own machine. Bank import is optional and runs on your own Plaid account.

<p align="center">
  <img src="docs/screenshots/mac-dashboard.png" alt="Cedar on macOS: the Dashboard" width="840">
</p>

<p align="center">
  <img src="docs/screenshots/ios-dashboard.png" alt="Cedar on iPhone: Dashboard" width="252">
  &nbsp;&nbsp;
  <img src="docs/screenshots/ios-activity.png" alt="Cedar on iPhone: Activity" width="252">
</p>

<p align="center"><sub>Screenshots use the built-in demo data (<code>make mock</code>), not a real person's finances.</sub></p>

## Install on a Mac

Needs macOS 15 (Sequoia) or later.

1. Go to [Releases](https://github.com/Ocean-Ch/cedar/releases/latest) and download `Cedar-<version>.dmg`.
2. Open it and drag **Cedar** into **Applications**.
3. Open Cedar from Applications.

If macOS says it can't verify the developer, the build isn't signed. Click **Done**, then open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the message about Cedar. You only do this once per version. The release notes say whether a build is signed.

Everything works without bank sync: add accounts and transactions by hand, or import a bank's CSV export from **Settings → Data**. To pull transactions in automatically, see [Bank sync](#bank-sync-bring-your-own-plaid-keys).

There's also a step-by-step setup guide written for AI assistants: [`skills/cedar-setup/SKILL.md`](skills/cedar-setup/SKILL.md). It's plain Markdown, so any agent (Claude, ChatGPT, Codex) can follow it. Inside this repo, Claude Code and Codex also load it as the `cedar-setup` skill through symlinks in `.claude/skills/` and `.agents/skills/`. It walks you through install, Plaid, and the MCP server.

## What it does

- **Accounts:** chequing, savings, credit, investment, and cash, each in its own currency. Totals convert into one display currency.
- **Transactions:** entered by hand, imported from CSV, or synced from your bank. One category and any number of tags each.
- **Categories and rules:** built-in categories plus your own. Rules categorize or tag transactions by merchant automatically.
- **Budgets:** weekly, monthly, or custom-range limits per category, showing what's left and what's over.
- **Net worth:** calculated from your accounts, with a chart over time.
- **Bank sync (optional):** Plaid, on your own API keys.

How it all works, screen by screen: [`docs/guide.md`](docs/guide.md).

<p align="center">
  <img src="docs/screenshots/mac-transactions.png" alt="Cedar on macOS: Transactions" width="840">
</p>

## Bank sync: bring your own Plaid keys

Cedar has no server and no shared Plaid account. To import transactions automatically, you sign up with [Plaid](https://plaid.com) yourself and give Cedar your own keys. Cedar stores them in your Keychain and talks to Plaid directly from your Mac. Plaid bills you, not Cedar, and for most people it's free.

Your keys are yours. Don't share them; anyone using them uses up your bank connections.

### Setup

1. [Create a Plaid account](https://dashboard.plaid.com/signup). When asked how you'll use Plaid, choose **Personal use**.
2. Apply for the [Trial plan](https://dashboard.plaid.com/trial-plan). It's usually approved right away and works with real banks.
3. Open [API keys](https://dashboard.plaid.com/developers/keys) and copy your **client ID** and **Production secret**. Not the Sandbox secret; Sandbox only returns fake data.
4. In Cedar, go to **Settings → Bank Sync → Set Up Bank Sync** and paste them in.
5. Go to **Accounts → Connect Bank** and sign in to your bank in the window that opens.
6. Choose which Cedar account each bank account goes into (usually "create new"), and Cedar pulls in your history.

Some banks (Chase, for example) sign you in on their own website. That works out of the box, but Plaid can take a little while to enable those banks on a new account.

### What it costs

**An Item is a bank login, not an account.** One login that shows your chequing, savings, and credit card is one Item. Plaid bills per Item, so what matters is how many *banks* you connect.

**Transactions is a monthly subscription per Item**, charged while the connection exists whether or not you sync. Removing a connection stops the charge, but on the Trial plan it does not give the slot back.

| Plan | Cost | Limit |
| --- | --- | --- |
| Sandbox | Free | Fake data only (`Cedar-Sandbox` scheme) |
| Trial | **Free** | **10 Items**, real bank data |
| Pay as you go | Per Item, no minimum | Unlimited |
| Growth / Custom | Minimum spend, annual commitment | Unlimited |

The Trial plan covers the products Cedar uses (Transactions, Balance, Investments, and more). A main bank, a second bank, a credit card issuer, and a brokerage is four Items. Trial is available to new Plaid teams in the US and Canada created on or after 2026-04-15 that haven't already applied for Production access.

Past 10 Items you'd move to Pay as you go. Plaid doesn't publish prices; community reports put Transactions around $0.30 per Item per month, with some reports up to $3.00:

| Bank logins | Plan | Estimated monthly |
| --- | --- | --- |
| 1–10 | Trial | $0 |
| 12 | Pay as you go | ~$3.60 |
| 20 | Pay as you go | ~$6.00 |
| 50 | Pay as you go | ~$15.00 |

Your actual rate shows in the Plaid dashboard once you apply for Production. Check it there.

Cedar only uses endpoints covered by that subscription ([`/transactions/sync`](https://plaid.com/docs/api/products/transactions/#transactionssync) and `/accounts/get`). Per-call endpoints like `/transactions/refresh` and `/accounts/balance/get` are never called automatically, so syncing can't run up a bill.

More on Plaid pricing: [plans](https://support.plaid.com/hc/en-us/articles/16110502116887-What-are-Plaid-s-prices-and-pricing-plans-and-how-do-they-differ) · [billing model](https://plaid.com/docs/account/billing/) · [free usage](https://support.plaid.com/hc/en-us/articles/16194695660311-Can-I-use-Plaid-for-free).

## Using Cedar with an AI agent

`mcp/server.mjs` is an MCP server that lets Claude or another agent read your accounts, transactions, budgets, and reports, and make changes through the same rules the app uses. Its `cedar_docs` tool serves this repo's docs, so the agent can also explain how Cedar works or walk you through setup.

The data tools talk to a local API (`http://127.0.0.1:8722`) that only exists in debug builds run from Xcode. The downloaded app doesn't include it. To use it, build from source (below), run the `Cedar` scheme, then:

```bash
cd mcp && npm install
```

Claude Code picks the server up from the repo's `.mcp.json`. For other clients, run `node mcp/server.mjs` as a stdio server. Full steps: [`skills/cedar-setup/SKILL.md`](skills/cedar-setup/SKILL.md).

## Building from source

Needs Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The Xcode project is generated, not checked in:

```bash
xcodegen generate
open Cedar.xcodeproj
```

| Scheme | Database | Notes |
| --- | --- | --- |
| `Cedar` | `cedar.sqlite` | The Mac app, debug build, with the local API for MCP. |
| `Cedar (Release)` | `cedar.sqlite` | The Mac app as shipped. No debug API. |
| `Cedar-Mock` | `cedar-mock.sqlite` | Seeds two years of demo data on first launch. |
| `Cedar-Sandbox` | `cedar-sandbox.sqlite` | Plaid sandbox, separate Keychain entries. |
| `CedarMobile` | `cedar-mock.sqlite` | The iPhone app in the simulator. |

The Mac app is sandboxed, so databases live in `~/Library/Containers/com.oceanchen.Cedar/Data/Library/Application Support/`. The first sandboxed launch moves them there from `~/Library/Application Support/`, where the unsigned DMG still keeps them ([`docs/mac-distribution.md`](docs/mac-distribution.md)). The mock and sandbox schemes never touch `cedar.sqlite`.

Signing uses the maintainer's team (`BL28B363Z5`). To build yourself, pick your own team under **Signing & Capabilities**.

Demo app in one step (reseed with `make reset-mock-db` first if the data is old):

```bash
make mock
```

Tests (quit any running Cedar first, or the test runner hangs):

```bash
xcodebuild test -scheme Cedar -destination 'platform=macOS'
```

## Releasing

Push a tag like `v1.2.0`. [`.github/workflows/release.yml`](.github/workflows/release.yml) builds `Cedar (Release)`, packages a DMG, and attaches it to a GitHub Release. Without signing secrets the build is unsigned and the release notes say how to open it. The workflow file lists the secrets that turn on Developer ID signing and notarization. To build the same DMG locally:

```bash
xcodegen generate && scripts/build-release.sh
```

Both apps ship through TestFlight, which is the main channel for the Mac too. [`scripts/upload-testflight.sh`](scripts/upload-testflight.sh) archives `CedarMobile` and `Cedar (Release)` and uploads them to App Store Connect (app "Cedar Ledger"), signed with an App Store Connect API key. Set `PLATFORM=ios` or `PLATFORM=macos` to upload one; the default is both. The key needs the Admin role, because only Admin keys may use Apple's cloud-managed distribution certificate. Testers in the internal group get each build automatically once Apple finishes processing it. The unsigned DMG stays for people without an Apple account; it can't use ledger sync. Details, and the one-time setup on Apple's sites: [`docs/mac-distribution.md`](docs/mac-distribution.md).

```bash
ASC_KEY_ID=<key id> ASC_ISSUER_ID=<issuer id> scripts/upload-testflight.sh
```

The app icon is drawn by [`scripts/render-app-icon.swift`](scripts/render-app-icon.swift); its header says how to regenerate the asset set.

## Docs

| Doc | What's in it |
| --- | --- |
| [`docs/guide.md`](docs/guide.md) | How the app works, for users and agents |
| [`docs/mac-distribution.md`](docs/mac-distribution.md) | TestFlight and the DMG, the App Sandbox, where the data lives |
| [`skills/cedar-setup/SKILL.md`](skills/cedar-setup/SKILL.md) | Step-by-step setup, written for an AI agent to follow |
| [`docs/architecture.md`](docs/architecture.md) | Layering rules and how to add things |
| [`docs/reference.md`](docs/reference.md) | Domain model and service layer |
| [`docs/product.md`](docs/product.md) | Visual language and UX principles |
| [`docs/ios-migration.md`](docs/ios-migration.md) | The iPhone app and how to check it |
| [`docs/sync.md`](docs/sync.md) | How the Mac and iPhone share one ledger (sync server in `server/sync/`) |
| [`docs/roadmap.md`](docs/roadmap.md) | What's done and what's next |

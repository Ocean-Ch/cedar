---
name: cedar-setup
description: Walk someone through setting up Cedar, the local-first personal finance app for Mac: installing it, optional Plaid bank sync with their own free Plaid account, and optionally connecting Cedar's MCP server so an AI agent can read and organize their finances. Use when a user asks to install, set up, or get started with Cedar, connect a bank to Cedar, or hook Cedar up to Claude or another agent.
---

# Cedar setup

You are helping someone set up Cedar. Many users are not technical. Go one step at a time, say exactly what to click, wait for them to confirm each step, and don't move on until it worked.

For how the app itself works (screens, balances, transfers, categories), read `docs/guide.md`, or call the `cedar_docs` tool with topic `guide` if the Cedar MCP server is connected.

## Ground rules

- **Never ask for secrets in chat.** Plaid keys, bank passwords, and verification codes go into Cedar or the bank's own sign-in window, never into the conversation. If the user pastes one, tell them to rotate it in the Plaid dashboard.
- **Plaid keys are personal.** Each person needs their own Plaid account. Sharing keys shares the owner's 10 free bank connections and their bill.
- **Bank sync is optional.** Cedar works fully without it: manual accounts, manual transactions, CSV import.

## Step 0: Find out what they want

Ask which of these they want. Only do the parts they need.

1. **Just the app** (track things by hand or from CSV exports) → Step 1, then stop.
2. **Automatic bank import** → Step 1, then Step 2.
3. **An AI agent working with their Cedar data** → Step 3. This needs a Mac with Xcode and builds Cedar from source.

## Step 1: Install the app

Requirements: a Mac on macOS 15 (Sequoia) or later.

1. Open the Releases page: <https://github.com/Ocean-Ch/cedar/releases/latest>.
2. Under **Assets**, download `Cedar-<version>.dmg`.
3. Open the downloaded file. In the window that appears, drag **Cedar** onto **Applications**.
4. Open **Applications** and double-click **Cedar**.
5. If macOS says Cedar "can't be opened" or it "can't verify the developer" (the release notes say whether the build is signed):
   - Click **Done** (not Move to Trash).
   - Open **System Settings → Privacy & Security**, scroll to the bottom, find the message about Cedar, click **Open Anyway**, and confirm with their password or Touch ID.
   - This is needed once per version.
6. Cedar opens on an empty Dashboard. That's expected.

To use it by hand: **Accounts → Add Account** for each account (name, type, currency, current balance as the opening balance), then **+ New Transaction** to add transactions. Bank CSV exports can be imported from **Settings → Data → Import CSV**.

## Step 2: Bank sync with Plaid

Cedar talks to banks through Plaid, using the user's own Plaid account. Plaid's free **Trial** plan covers up to 10 bank logins with real data, which is enough for most people.

Explain before starting: each bank *login* uses one of the 10 slots (one login with chequing, savings, and a card is one slot), and **removing a connection does not give the slot back**. So connect each bank once and don't experiment with connect/remove.

1. **Create a Plaid account** at <https://dashboard.plaid.com/signup>. When asked how they'll use Plaid, choose **Personal use**. Confirm their email.
2. **Apply for the Trial plan** at <https://dashboard.plaid.com/trial-plan>. It's usually approved right away. If it's pending, stop here and continue once approved.
3. **Get the keys** at <https://dashboard.plaid.com/developers/keys>. They need the **client ID** and the **Production** secret. Not the Sandbox secret: Sandbox only returns fake data.
4. **Put the keys in Cedar.** In Cedar: **Settings → Bank Sync → Set Up Bank Sync**. Paste the client ID and Production secret into the form and save. They are stored in the Mac's Keychain.
5. **Connect a bank.** **Accounts → Connect Bank**. A secure window opens with the bank's own sign-in. They sign in, approve, and pick which accounts to share.
6. **Map the accounts.** Cedar lists each bank account. For each one, keep **create new** (usual), or choose an existing Cedar account if they were already tracking it by hand.
7. **Sync.** Cedar pulls history right away. The first sync can take a few minutes while Plaid gathers older transactions. **Sync Banks** on the Accounts screen pulls new ones later.

Troubleshooting:

| Symptom | Fix |
| --- | --- |
| "Invalid client ID or secret" | They copied the Sandbox secret. Use the Production one. |
| Chase or another big bank fails after sign-in | Plaid can take a while to enable those banks for a new account. Try again in a day. |
| A new card at an already-connected bank is missing | **Settings → Bank Sync**, open that bank's menu, **Add a new account…**. Don't use Connect Bank again; that would use a second slot. |
| Balances don't match the bank | **Settings → Bank Sync → Reconcile Balances** on that connection. |

## Step 3: Connect an AI agent (MCP)

Cedar includes an MCP server (`mcp/server.mjs`) that lets an agent read accounts, transactions, budgets, and reports, and make changes through the same rules the app uses. It talks to a local API that **only exists in debug builds run from Xcode**. The downloaded app doesn't include it, on purpose. So this step means building Cedar from source.

Before starting, warn the user about their data. The Xcode build is sandboxed, like the TestFlight app. Its first launch **moves** the ledger from `~/Library/Application Support/cedar.sqlite` into its sandbox container, `~/Library/Containers/com.oceanchen.Cedar/Data/Library/Application Support/cedar.sqlite`. After that:

- The TestFlight app and the Xcode build share that one file. Never run both at once.
- The unsigned downloaded app (the GitHub DMG) isn't sandboxed and won't see it. It would start an empty ledger in the old place. Have them quit it before the first Xcode run and stop using it.

1. **Install the tools.**
   - Xcode from the Mac App Store, opened once so it finishes installing.
   - Homebrew from <https://brew.sh> if they don't have it.
   - In Terminal: `brew install xcodegen node`
2. **Get the code and generate the project.**
   ```bash
   git clone https://github.com/Ocean-Ch/cedar.git
   cd cedar
   xcodegen generate
   open Cedar.xcodeproj
   ```
3. **Set signing to their own Apple ID.** In Xcode, select the **Cedar** target → **Signing & Capabilities** → **Team** → their own team. A free Apple ID's "Personal Team" works. `xcodegen generate` resets this, so redo it after regenerating.
4. **Run it.** Pick the **Cedar** scheme at the top of the window and press **Run** (⌘R). That scheme turns on the local API at `http://127.0.0.1:8722`. Cedar opens; leave it running.
5. **Install the MCP server's dependencies.**
   ```bash
   cd mcp && npm install
   ```
6. **Register the server with their agent.**
   - **Claude Code**, inside the `cedar` folder: nothing to do. The repo's `.mcp.json` registers it; approve it when Claude Code asks. From anywhere else: `claude mcp add cedar -- node /full/path/to/cedar/mcp/server.mjs`
   - **Claude Desktop**: Settings → Developer → Edit Config, and add to `mcpServers`:
     ```json
     "cedar": { "command": "node", "args": ["/full/path/to/cedar/mcp/server.mjs"] }
     ```
     Then restart Claude Desktop.
7. **Check it.** Call `cedar_health`. It should return `"ok": true` and `"environment": "production"` (their real data). If it can't connect, Cedar isn't running from Xcode with the Cedar scheme.

Once connected: read tools are safe to use freely. Anything that changes data (categorizing, marking transfers, creating rules, deleting) changes their real ledger, so confirm before bulk changes and before any delete.

## When you're done

Tell the user what's set up, where their data lives, and that `docs/guide.md` explains the screens. The downloaded unsigned app keeps it in `~/Library/Application Support/cedar.sqlite`. The TestFlight app and Xcode builds keep it in `~/Library/Containers/com.oceanchen.Cedar/Data/Library/Application Support/cedar.sqlite`. To back it up, copy that file while Cedar is closed.

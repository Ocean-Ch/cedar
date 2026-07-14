#!/usr/bin/env node
// Cedar MCP server — a thin stdio bridge to the app's loopback debug API.
//
// Every tool is an HTTP call to the running Cedar app (DEBUG build launched
// from Xcode with CEDAR_DEBUG_API set). The app enforces the contract: GET
// routes are read-only, and every mutation goes through the same use cases
// the UI uses, so an agent can never bypass domain invariants. This process
// holds no state and touches no files.
//
// Env: CEDAR_API_URL overrides the default http://127.0.0.1:8722.

import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { z } from "zod";

const BASE_URL = process.env.CEDAR_API_URL ?? "http://127.0.0.1:8722";

const server = new McpServer(
  { name: "cedar", version: "1.0.0" },
  {
    instructions: [
      "Tools for Cedar, a local-first personal finance app. They talk to the app's",
      "loopback debug API, so the Cedar app must be running (launched from Xcode with",
      "CEDAR_DEBUG_API set). Call cedar_health first: it reports whether the app is up",
      "and — important — whether it is running against the PRODUCTION database",
      "(cedar.sqlite, the user's real finances) or a sandbox/mock one. Mutating tools",
      "(sync, reconcile, mark_transfer, set_category, create_rule…) change real data in",
      "production; prefer read tools for analysis and confirm with the user before bulk",
      "mutations. cedar_query accepts arbitrary read-only SQL for anything the shaped",
      "tools don't cover.",
    ].join(" "),
  }
);

async function call(method, path, { query, body } = {}) {
  const url = new URL(path, BASE_URL);
  // searchParams.set encodes spaces as '+'; the debug server only accepts %20.
  const pairs = Object.entries(query ?? {})
    .filter(([, v]) => v !== undefined && v !== null && v !== "")
    .map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(String(v))}`);
  if (pairs.length) url.search = "?" + pairs.join("&");
  let response;
  try {
    response = await fetch(url, {
      method,
      headers: body ? { "Content-Type": "application/json" } : undefined,
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(310_000), // outlast the app's 300s action cap
    });
  } catch (error) {
    throw new Error(
      `Could not reach Cedar at ${BASE_URL} (${error.cause?.code ?? error.message}). ` +
        "The Cedar app must be running with CEDAR_DEBUG_API set — ask the user to run " +
        "a Cedar scheme from Xcode."
    );
  }
  const text = await response.text();
  if (!response.ok) {
    throw new Error(`Cedar API ${response.status}: ${text}`);
  }
  return text;
}

// Wraps a handler so thrown errors surface as MCP tool errors, not crashes.
function tool(name, description, shape, handler) {
  server.tool(name, description, shape, async (args) => {
    try {
      return { content: [{ type: "text", text: await handler(args ?? {}) }] };
    } catch (error) {
      return { isError: true, content: [{ type: "text", text: String(error.message ?? error) }] };
    }
  });
}

// ---------- Reads ----------

tool(
  "cedar_health",
  "Check that the Cedar app is reachable and which environment/database it is running against (production = the user's real finances). Call this first in a session. mainActorResponsive: false means a long action or query is occupying the app and other endpoints will queue behind it — wait and re-check rather than retrying them. pid/launchedAt identify the serving instance: if they don't change after the user relaunches the app, a stale instance still holds the port — ask the user to quit ALL Cedar instances and relaunch.",
  {},
  () => call("GET", "/health")
);

tool(
  "cedar_accounts",
  "List accounts with opening and live balances. Balances are signed: negative = debt/overdraft (credit cards owe when negative).",
  {},
  () => call("GET", "/screens/accounts")
);

tool(
  "cedar_account_flows",
  "Per-account cash-flow decomposition over a window — the IN/OUT numbers on account cards plus the hidden terms (startBalance, transfersNet) satisfying liveBalance == startBalance + inflow − outflow + transfersNet.",
  { range: z.enum(["1M", "3M", "1Y", "5Y", "all"]).optional().describe("Window (default 1M)") },
  ({ range }) => call("GET", "/screens/account-flows", { query: { range } })
);

tool(
  "cedar_transactions",
  "List transactions with filters. Transfer legs carry a transferPairId; needsReview=true means unseen/uncategorized. Amounts are signed strings (negative = money out).",
  {
    accountId: z.string().uuid().optional(),
    review: z.boolean().optional().describe("Only rows flagged for review (unseen)"),
    uncategorized: z.boolean().optional().describe("Only rows with no category"),
    pending: z.boolean().optional().describe("Only pending (not yet posted) rows"),
    transfers: z.boolean().optional().describe("Only transfer legs"),
    from: z.string().optional().describe("YYYY-MM-DD inclusive"),
    to: z.string().optional().describe("YYYY-MM-DD inclusive"),
    q: z.string().optional().describe("Case-insensitive merchant substring"),
    limit: z.number().int().positive().optional().describe("Max rows returned (default 200)"),
  },
  (args) => call("GET", "/screens/transactions", { query: args })
);

tool(
  "cedar_categories",
  "List categories (id, name, kind expense|income, parent, isSystem). Needed for set_category / create_rule by id; both also accept categoryName.",
  {},
  () => call("GET", "/screens/categories")
);

tool(
  "cedar_rules",
  "List categorization rules (condition, action, priority, active). Rules are L1 of the auto-categorization pipeline and beat the Plaid category map.",
  {},
  () => call("GET", "/screens/rules")
);

tool(
  "cedar_plaid_status",
  "Plaid connections and account links, including bank-reported balance vs Cedar's computed balance and their drift. Non-zero drift means missing or duplicated transactions — suggest cedar_reconcile_balances or investigation.",
  {},
  () => call("GET", "/screens/plaid")
);

tool(
  "cedar_net_worth",
  "Current net worth with per-account/asset/liability breakdown (display currency), optionally with the daily history series the dashboard chart plots.",
  { history: z.boolean().optional().describe("Also return the daily net-worth series") },
  async ({ history }) => {
    const netWorth = await call("GET", "/reports/networth");
    if (!history) return netWorth;
    const series = await call("GET", "/reports/networth-history");
    return `${netWorth}\n${series}`;
  }
);

tool(
  "cedar_spending_report",
  "Spending or income by category over a date range (defaults to the current month). Transfer legs are excluded.",
  {
    from: z.string().optional().describe("YYYY-MM-DD"),
    to: z.string().optional().describe("YYYY-MM-DD"),
    kind: z.enum(["expense", "income"]).optional().describe("Default expense"),
  },
  (args) => call("GET", "/reports/spending", { query: args })
);

tool(
  "cedar_suggest_transfer_pairs",
  "Suggested transfer pairings among unpaired transactions. autoPairs = what the next sync would link automatically; reviewCandidates = plausible manual pairs (wires, P2P, cross-currency) with the evidence (shared bank reference codes, equal amounts). Confirm good ones via cedar_mark_transfer.",
  {},
  () => call("GET", "/suggest/transfer-pairs")
);

tool(
  "cedar_query",
  "Run an arbitrary read-only SQL query against Cedar's SQLite database (SELECT/EXPLAIN only; writes are rejected). Escape hatch for analysis the shaped tools don't cover. Use cedar_tables/DDL via: SELECT name, sql FROM sqlite_master WHERE type='table'. Note the table name `transaction` needs quoting.",
  { sql: z.string().describe("The SQL to run") },
  ({ sql }) => call("GET", "/db/query", { query: { sql } })
);

// ---------- Actions ----------

tool(
  "cedar_sync",
  "Run a Plaid transaction sync (all connections, or one by connectionId), then the categorization backfill — same pipeline as the app's own sync. Returns per-connection added/modified/removed counts. May take a while on first sync.",
  { connectionId: z.string().uuid().optional().describe("Sync only this connection") },
  ({ connectionId }) => call("POST", "/actions/sync", { body: { connectionId } })
);

tool(
  "cedar_reconcile_balances",
  "Rewrite linked accounts' opening balances so Cedar's live balance matches what the bank reports right now (per connection, or all). Use when cedar_plaid_status shows drift the user can't explain by pending items. This intentionally overwrites opening balances.",
  { connectionId: z.string().uuid().optional().describe("Reconcile only this connection") },
  ({ connectionId }) => call("POST", "/actions/reconcile-balances", { body: { connectionId } })
);

tool(
  "cedar_mark_transfer",
  "Pair two existing transactions as one internal transfer (one negative leg, one positive, different accounts; cross-currency legs with different magnitudes are fine). Paired transfers drop out of spending/income reports. The pair is stamped transferSource:'manual', so sync's automatic reconcile pass never unlinks it — only cedar_unmark_transfer does.",
  {
    firstId: z.string().uuid().describe("Transaction id of one leg"),
    secondId: z.string().uuid().describe("Transaction id of the other leg"),
  },
  ({ firstId, secondId }) => call("POST", "/actions/mark-transfer", { body: { firstId, secondId } })
);

tool(
  "cedar_unmark_transfer",
  "Undo a transfer pairing (both legs become normal transactions and count in reports again). Pass either leg's transaction id.",
  { id: z.string().uuid() },
  ({ id }) => call("POST", "/actions/unmark-transfer", { body: { id } })
);

tool(
  "cedar_set_category",
  "Categorize one transaction (stamps the category as user-intent 'manual' and clears its review flag). Identify the category by id or by exact name (case-insensitive). Pass clear:true instead to uncategorize — the row re-enters the review queue (follow with cedar_mark_seen to acknowledge it).",
  {
    transactionId: z.string().uuid(),
    categoryId: z.string().uuid().optional(),
    categoryName: z.string().optional().describe("Alternative to categoryId, e.g. \"Groceries\""),
    clear: z.boolean().optional().describe("Remove the category instead (mutually exclusive with categoryId/categoryName)"),
  },
  (args) => call("POST", "/actions/set-category", { body: args })
);

tool(
  "cedar_mark_seen",
  "Acknowledge uncategorized transactions without categorizing them — moves them from the review queue's New bucket to Seen. For rows that are legitimately nothing to budget.",
  { ids: z.array(z.string().uuid()).min(1).describe("Transaction ids to mark seen") },
  ({ ids }) => call("POST", "/actions/mark-seen", { body: { ids } })
);

tool(
  "cedar_create_rule",
  "Create a persistent categorization rule: merchant-contains → set category. Rules apply to future imports; run cedar_run_categorization afterwards to apply to the existing backlog.",
  {
    merchantContains: z.string().describe("Case-insensitive merchant substring to match"),
    categoryId: z.string().uuid().optional(),
    categoryName: z.string().optional().describe("Alternative to categoryId"),
    name: z.string().optional().describe("Rule name (defaults to \"<merchant> → <category>\")"),
  },
  (args) => call("POST", "/actions/create-rule", { body: args })
);

// The color palette and default icon mirror the app's New Category sheet
// (NewCategoryViewModel); unknown colors render as the app's fallback tint.
const categoryColors = z.enum([
  "indigo", "blue", "teal", "cyan", "green", "mint", "emerald", "yellow",
  "orange", "red", "pink", "purple", "brown", "gray",
]);

tool(
  "cedar_create_category",
  "Create a new category. Names must be unique (case-insensitive) — creation fails on a duplicate. Defaults: kind expense, color indigo, icon tag.fill.",
  {
    name: z.string().describe('Category name, e.g. "Subscriptions"'),
    kind: z.enum(["expense", "income"]).optional().describe("Default expense"),
    color: categoryColors.optional(),
    icon: z.string().optional().describe('SF Symbol name, e.g. "cart.fill"'),
    parentCategoryId: z.string().uuid().optional().describe("Make this a subcategory of an existing category"),
    parentCategoryName: z.string().optional().describe("Alternative to parentCategoryId"),
  },
  (args) => call("POST", "/actions/create-category", { body: args })
);

tool(
  "cedar_update_category",
  "Rename or restyle an existing category (name, kind, color, icon). Changing kind moves it between the expense and income reports. Identify the category by id or exact name (case-insensitive).",
  {
    categoryId: z.string().uuid().optional(),
    categoryName: z.string().optional().describe("Alternative to categoryId"),
    name: z.string().optional().describe("New name (must not collide with another category)"),
    kind: z.enum(["expense", "income"]).optional(),
    color: categoryColors.optional(),
    icon: z.string().optional().describe('SF Symbol name, e.g. "cart.fill"'),
  },
  (args) => call("POST", "/actions/update-category", { body: args })
);

tool(
  "cedar_delete_category",
  "Delete a category — destructive, confirm with the user first. Its transactions move to the reassignTo category; with no reassignTo they become uncategorized and re-enter the review queue. Rules targeting it are retargeted (or deactivated when no reassignTo). The response reports how many transactions and rules were affected.",
  {
    categoryId: z.string().uuid().optional(),
    categoryName: z.string().optional().describe("Alternative to categoryId"),
    reassignToId: z.string().uuid().optional().describe("Category to move the deleted category's transactions and rules to"),
    reassignToName: z.string().optional().describe("Alternative to reassignToId"),
  },
  (args) => call("POST", "/actions/delete-category", { body: args })
);

tool(
  "cedar_run_categorization",
  "Run the auto-categorization pipeline over existing rows. scope=backlog (default) fills only uncategorized rows; scope=reapply also re-derives rows categorized by automatic layers (never touches manual categorizations).",
  { scope: z.enum(["backlog", "reapply"]).optional() },
  ({ scope }) => call("POST", "/actions/run-categorization", { body: { scope } })
);

const transport = new StdioServerTransport();
await server.connect(transport);

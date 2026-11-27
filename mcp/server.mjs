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

import { readFile } from "node:fs/promises";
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
      "(sync, reconcile, mark_transfer, set_category, set_tags, create_rule,",
      "account/transaction/tag/budget CRUD…) change real data in production; prefer read",
      "tools for analysis and",
      "confirm with the user before bulk mutations and any delete. cedar_query accepts",
      "arbitrary read-only SQL for anything the shaped tools don't cover.",
      "cedar_docs works without the app: use it to explain how Cedar works or to walk",
      "the user through installing it, setting up Plaid bank sync, or connecting this server.",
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

// ---------- Docs (no app needed) ----------

// Served from the repo this server lives in, so they never drift from it.
const DOCS = {
  guide: { file: "docs/guide.md", about: "How Cedar works: screens, balances, transfers, categories and rules, bank sync, CSV, common problems." },
  setup: { file: ".claude/skills/cedar-setup/SKILL.md", about: "Step-by-step setup: install the app, Plaid bank sync, and this MCP server." },
  readme: { file: "README.md", about: "Install steps, Plaid costs and setup, building from source." },
  architecture: { file: "docs/architecture.md", about: "For developers: layering rules and how to add things." },
  reference: { file: "docs/reference.md", about: "For developers: the domain model and service layer." },
};

tool(
  "cedar_docs",
  "Read Cedar's own documentation. Works whether or not the app is running. Call with no topic to list topics. Use 'guide' to answer questions about how the app works, and 'setup' to walk the user through installing Cedar, setting up Plaid bank sync, or connecting this MCP server.",
  { topic: z.enum(Object.keys(DOCS)).optional().describe("Omit to list topics") },
  async ({ topic }) => {
    if (!topic) {
      return Object.entries(DOCS).map(([name, d]) => `${name}: ${d.about}`).join("\n");
    }
    return readFile(new URL(`../${DOCS[topic].file}`, import.meta.url), "utf8");
  }
);

// ---------- Reads ----------

tool(
  "cedar_health",
  "Check that the Cedar app is reachable and which environment/database it is running against (production = the user's real finances). Call this first in a session. mainActorResponsive: false means a long action or query is occupying the app and other endpoints will queue behind it — wait and re-check rather than retrying them. pid/launchedAt identify the serving instance: if they don't change after the user relaunches the app, a stale instance still holds the port — ask the user to quit ALL Cedar instances and relaunch. builtAt is the running executable's build time (bumps every rebuild): use it to confirm a code fix is actually deployed to this instance — if builtAt predates the fix, the instance is a stale build even if the routes look current.",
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
  "Per-account cash-flow decomposition over a window — the IN/OUT numbers on account cards plus the hidden terms (startBalance, gross transfersIn/transfersOut and their difference transfersNet) satisfying liveBalance == startBalance + inflow − outflow + transfersNet.",
  { range: z.enum(["1M", "3M", "1Y", "5Y", "all"]).optional().describe("Window (default 1M)") },
  ({ range }) => call("GET", "/screens/account-flows", { query: { range } })
);

tool(
  "cedar_transactions",
  "List transactions with filters. Transfer legs carry a transferPairId; needsReview=true means unseen/uncategorized. Amounts are signed strings (negative = money out). Each row lists its tag names (absent when it has none). Rows are verbose (~40 lines each): a full month at a high limit overflows the response, so for month-scale analysis start from cedar_spending_report and use cedar_query (e.g. GROUP BY merchant, ORDER BY amount) to drill in, or narrow with q/accountId/uncategorized.",
  {
    accountId: z.string().uuid().optional(),
    review: z.boolean().optional().describe("Only rows flagged for review (unseen)"),
    uncategorized: z.boolean().optional().describe("Only rows with no category"),
    pending: z.boolean().optional().describe("Only pending (not yet posted) rows"),
    transfers: z.boolean().optional().describe("Only transfer legs"),
    from: z.string().optional().describe("YYYY-MM-DD inclusive"),
    to: z.string().optional().describe("YYYY-MM-DD inclusive"),
    q: z.string().optional().describe("Case-insensitive merchant substring"),
    tagId: z.string().uuid().optional().describe("Only rows carrying this tag"),
    tagName: z.string().optional().describe("Alternative to tagId, e.g. \"Reimbursable\""),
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
  "cedar_tags",
  "List tags with how many transactions carry each and how many rules add it. Tags are a free-form second axis on transactions — a row has exactly one category but any number of tags, so they are the way to mark cross-cutting things (Reimbursable, Tax-Deductible, Vacation 2026) without distorting the category reports. Needed for the tagId form of the other tag tools; all of them also accept tagName.",
  {},
  () => call("GET", "/screens/tags")
);

tool(
  "cedar_budgets",
  "Budget vs. actual for every budgeted category as of a date: amount, spent, remaining, percentUsed (0-100+), isOverBudget, plus totals. Read the windowStart/windowEnd on each row before drawing a conclusion — weekly and monthly budgets snap to the CALENDAR week/month containing the asOf date, so \"am I over budget?\" is answered about the current calendar period, not a trailing 30 days, and early in a month a low percentUsed is expected rather than good news. Amounts are in the display currency: budgets carry no currency of their own, and spend from every account is converted before being measured. One budget per category, expense categories only.",
  {
    asOf: z.string().optional().describe("YYYY-MM-DD to evaluate against (default today) — shifts the weekly/monthly window, so use it to review a past period"),
  },
  ({ asOf }) => call("GET", "/screens/budgets", { query: { asOf } })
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
  "Spending or income by category over a date range (defaults to the current month; `to` is inclusive). Transfer legs are excluded, and so are UNCATEGORIZED rows — uncategorizedCount says how many were skipped (list them with cedar_transactions uncategorized:true). An unexpectedly large category is worth drilling into: a bank reversal (e.g. a returned card payment, Plaid category BANK_FEES_INSUFFICIENT_FUNDS) is counted as spending while its offsetting leg sits uncategorized. Amounts are in the display currency, rounded to cents; percentOfTotal is 0-100.",
  {
    from: z.string().optional().describe("YYYY-MM-DD"),
    to: z.string().optional().describe("YYYY-MM-DD, inclusive"),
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
  "Pair two existing transactions as one internal transfer (one negative leg, one positive, different accounts; cross-currency legs with different magnitudes are fine). Also pairs a REVERSAL within one account — a charge and the exactly equal, opposite entry that undoes it, e.g. a card payment the bank returned. This is the durable way to take a reversal out of reports (clearing a category is not: the post-sync backfill re-categorizes it). Paired transfers drop out of spending/income reports. The pair is stamped transferSource:'manual', so sync's automatic reconcile pass never unlinks it — only cedar_unmark_transfer does.",
  {
    firstId: z.string().uuid().describe("Transaction id of one leg"),
    secondId: z.string().uuid().describe("Transaction id of the other leg"),
  },
  ({ firstId, secondId }) => call("POST", "/actions/mark-transfer", { body: { firstId, secondId } })
);

tool(
  "cedar_mark_transfer_to_account",
  "Record an outflow as money moved INTO a market-valued account — a brokerage linked through Plaid Investments (e.g. a Chase payment to Fidelity). Those accounts report no transactions, so there is no arriving leg for cedar_mark_transfer to pair with: this creates one (importSource 'contribution') and pairs the two as a manual transfer, so the outflow stops counting as spending. The brokerage's balance is unchanged — it follows the market. Same currency only. cedar_unmark_transfer undoes it and deletes the created leg.",
  {
    transactionId: z.string().uuid().describe("The outflow (negative amount)"),
    toAccountId: z.string().uuid().describe("The market-valued account the money went into"),
  },
  ({ transactionId, toAccountId }) =>
    call("POST", "/actions/mark-transfer-to-account", { body: { transactionId, toAccountId } })
);

tool(
  "cedar_unmark_transfer",
  "Undo a transfer pairing (both legs become normal transactions and count in reports again). Pass either leg's transaction id.",
  { id: z.string().uuid() },
  ({ id }) => call("POST", "/actions/unmark-transfer", { body: { id } })
);

tool(
  "cedar_set_category",
  "Categorize one transaction (stamps the category as user-intent 'manual' and clears its review flag). Identify the category by id or by exact name (case-insensitive). Pass clear:true instead to uncategorize — the row re-enters the review queue (follow with cedar_mark_seen to acknowledge it). Clearing is NOT durable: the backfill pass after every sync re-categorizes uncategorized rows from rules and the Plaid map. To keep a row out of reports, pair it (cedar_mark_transfer) instead.",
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
  "Create a persistent rule matched on a merchant substring. Its action sets a category, adds a tag, or (transferToAccountId) records matching outflows as transfers into a brokerage — a rule carries exactly one action, so name only one. Category/tag rules apply to future imports; run cedar_run_categorization afterwards to apply them to the existing backlog. Transfer rules apply at once.",
  {
    merchantContains: z.string().describe("Case-insensitive merchant substring to match"),
    categoryId: z.string().uuid().optional(),
    categoryName: z.string().optional().describe("Alternative to categoryId"),
    tagId: z.string().uuid().optional().describe("Instead of a category: add this tag to matching rows"),
    tagName: z.string().optional().describe("Alternative to tagId (the tag must already exist)"),
    transferToAccountId: z.string().uuid().optional().describe("Instead of a category or tag: record matching outflows as transfers into this market-valued (brokerage) account — see cedar_mark_transfer_to_account. Applies to existing rows immediately and on every sync."),
    name: z.string().optional().describe("Rule name (defaults to \"<merchant> → <category|tag>\")"),
  },
  (args) => call("POST", "/actions/create-rule", { body: args })
);

tool(
  "cedar_update_rule",
  "Edit an existing rule (get its id from cedar_rules): rename it, change the merchant substring it matches, retarget its action, or activate/deactivate it. Only the fields you pass change. merchantContains replaces the whole match condition with a single merchant-substring test, and category*/tag* replaces the whole action — a way to flatten a compound rule (allOf/amount/etc. built in the app) down to the simple form, or to switch a rule between categorizing and tagging. Name a category or a tag, not both. Run cedar_run_categorization afterwards to re-apply to existing rows.",
  {
    ruleId: z.string().uuid(),
    name: z.string().optional().describe("Rename the rule"),
    merchantContains: z.string().optional().describe("Replace the match condition with this case-insensitive merchant substring"),
    categoryId: z.string().uuid().optional(),
    categoryName: z.string().optional().describe("Alternative to categoryId — retarget the rule to this category"),
    tagId: z.string().uuid().optional().describe("Replace the action with: add this tag"),
    tagName: z.string().optional().describe("Alternative to tagId"),
    active: z.boolean().optional().describe("Enable (true) or disable (false) the rule without deleting it"),
  },
  (args) => call("POST", "/actions/update-rule", { body: args })
);

tool(
  "cedar_delete_rule",
  "Delete a categorization rule (get its id from cedar_rules) — destructive, confirm with the user first. Only the automation is removed: transactions it already categorized keep their categories; future imports simply stop matching it. To keep a rule but stop it firing, prefer cedar_update_rule with active:false.",
  { ruleId: z.string().uuid() },
  ({ ruleId }) => call("POST", "/actions/delete-rule", { body: { ruleId } })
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

// ---------- Tags ----------

tool(
  "cedar_create_tag",
  "Create a tag. Names must be unique (case-insensitive) — creation fails on a duplicate, because every other tag tool accepts a tagName. Creating a tag does not attach it to anything; follow with cedar_set_tags.",
  { name: z.string().describe('Tag name, e.g. "Reimbursable"') },
  (args) => call("POST", "/actions/create-tag", { body: args })
);

tool(
  "cedar_update_tag",
  "Rename a tag. Transactions keep it — the ledger stores tag ids, so a rename is invisible to it. Identify the tag by id or exact name (case-insensitive).",
  {
    tagId: z.string().uuid().optional(),
    tagName: z.string().optional().describe("Alternative to tagId — the CURRENT name"),
    name: z.string().describe("The new name (must not collide with another tag)"),
  },
  (args) => call("POST", "/actions/update-tag", { body: args })
);

tool(
  "cedar_delete_tag",
  "Delete a tag — destructive, confirm with the user first. It is stripped from every transaction that carries it; the transactions themselves and their categories are untouched. Rules that add this tag are NOT cleaned up: they survive pointing at a tag that no longer exists and quietly stop having any effect, so check the reported rulesAffected and retarget or delete them. Call cedar_tags first to see the counts before deciding.",
  {
    tagId: z.string().uuid().optional(),
    tagName: z.string().optional().describe("Alternative to tagId"),
  },
  (args) => call("POST", "/actions/delete-tag", { body: args })
);

tool(
  "cedar_set_tags",
  "Attach or detach tags across a batch of transactions. mode=replace (default) makes the listed tags the row's entire tag set — pass tagIds:[] with mode:replace to strip every tag; mode=add keeps existing tags and adds these; mode=remove takes only these away. Unlike amount/date/merchant, tags are Cedar's own annotation rather than a bank fact, so they stay editable on Plaid-imported rows. Tags must already exist (cedar_create_tag first); the response reports how many rows changed, how many already matched, and any ids that matched nothing.",
  {
    transactionIds: z.array(z.string().uuid()).min(1).describe("Transactions to tag"),
    tagIds: z.array(z.string().uuid()).optional(),
    tagNames: z.array(z.string()).optional().describe("Alternative/addition to tagIds, e.g. [\"Reimbursable\"]"),
    mode: z.enum(["replace", "add", "remove"]).optional().describe("Default replace"),
  },
  (args) => call("POST", "/actions/set-tags", { body: args })
);

// ---------- Budgets ----------

// Cedar stores rollover and alertThreshold and the New Budget sheet edits
// them, but nothing acts on either yet — no underspend is carried forward and
// no alert fires. They are exposed so an agent-created budget round-trips
// through the app's own sheet unchanged, not because they do anything.
const budgetPeriods = z.enum(["weekly", "monthly", "custom"]);

tool(
  "cedar_create_budget",
  "Create a budget for an expense category. One budget per category — creating a second is refused, pointing at the existing one (use cedar_update_budget instead). Income categories are refused too: budget spend counts money out only, so such a budget would sit at zero forever. weekly/monthly windows snap to the calendar and ignore an endDate; period \"custom\" requires one. Amount is in the display currency.",
  {
    categoryId: z.string().uuid().optional(),
    categoryName: z.string().optional().describe("Alternative to categoryId, e.g. \"Groceries\""),
    amount: z.string().describe('Positive decimal string, e.g. "600.00"'),
    period: budgetPeriods.optional().describe("Default: the user's preferred budget period"),
    startDate: z.string().optional().describe("YYYY-MM-DD (default today)"),
    endDate: z.string().optional().describe('YYYY-MM-DD — required for period "custom", refused otherwise'),
    rollover: z.boolean().optional().describe("Stored but not yet applied by Cedar"),
    alertThreshold: z.string().optional().describe('0-1 decimal, e.g. "0.9" for 90% (default). Stored but no alert fires yet'),
  },
  (args) => call("POST", "/actions/create-budget", { body: args })
);

tool(
  "cedar_update_budget",
  "Change a budget's amount, period, rollover, or alert threshold. Only the fields you pass change. Identify it by budgetId or — usually easier — the category it covers, since there is exactly one budget per category. The start/end dates cannot be edited: switching an open-ended budget to period \"custom\" is refused because there would be no end date to bound it; delete and recreate instead. Returns the budget's fresh spend summary.",
  {
    budgetId: z.string().uuid().optional(),
    categoryId: z.string().uuid().optional().describe("Alternative to budgetId — the category the budget covers"),
    categoryName: z.string().optional().describe("Alternative to budgetId, e.g. \"Groceries\""),
    amount: z.string().optional().describe('Positive decimal string, e.g. "600.00"'),
    period: budgetPeriods.optional(),
    rollover: z.boolean().optional().describe("Stored but not yet applied by Cedar"),
    alertThreshold: z.string().optional().describe('0-1 decimal. Stored but no alert fires yet'),
  },
  (args) => call("POST", "/actions/update-budget", { body: args })
);

tool(
  "cedar_delete_budget",
  "Delete a budget — confirm with the user first, though it is the mildest delete in Cedar: nothing else points at a budget, so transactions, categories and rules are untouched and only the target disappears from the Budgets tab. Identify it by budgetId or by the category it covers.",
  {
    budgetId: z.string().uuid().optional(),
    categoryId: z.string().uuid().optional().describe("Alternative to budgetId"),
    categoryName: z.string().optional().describe("Alternative to budgetId"),
  },
  (args) => call("POST", "/actions/delete-budget", { body: args })
);

// ---------- Account & transaction CRUD ----------

const accountTypes = z.enum(["chequing", "savings", "credit", "investment", "cash"]);

tool(
  "cedar_create_account",
  "Create a manual account. openingBalance is written once and can never be adjusted afterwards (live balance = openingBalance + transactions), so set it now if the account isn't starting from zero. Signed: a credit card carrying a balance starts negative.",
  {
    name: z.string().describe('Account name, e.g. "EQ Savings"'),
    type: accountTypes,
    currency: z.string().describe('ISO code, e.g. "CAD"'),
    openingBalance: z.string().optional().describe('Signed decimal string, e.g. "1234.56" (default 0)'),
  },
  (args) => call("POST", "/actions/create-account", { body: args })
);

tool(
  "cedar_update_account",
  "Rename, retype, or (manual accounts only) change the currency of an account. Currency changes on Plaid-linked accounts are refused — balances and transfer matching assume the bank's currency.",
  {
    accountId: z.string().uuid(),
    name: z.string().optional(),
    type: accountTypes.optional(),
    currency: z.string().optional().describe("ISO code — refused on Plaid-linked accounts"),
  },
  (args) => call("POST", "/actions/update-account", { body: args })
);

tool(
  "cedar_delete_account",
  "Delete a manual account AND all its transactions, including the partner leg of every transfer pair on OTHER accounts — highly destructive. Two-step: call without confirm for a dry-run that reports the blast radius (nothing is deleted), show it to the user and get their go-ahead, then repeat with confirm:true. Plaid-linked accounts are always refused — the user must unlink in Settings first.",
  {
    accountId: z.string().uuid(),
    confirm: z.boolean().optional().describe("true = actually delete; omit for the dry-run preview"),
  },
  (args) => call("POST", "/actions/delete-account", { body: args })
);

tool(
  "cedar_create_transaction",
  "Record a manual transaction. Amount is a signed decimal string (negative = money out), denominated in `currency` when given (converted into the account's currency at the cached rate; the entered figure is preserved as the row's original denomination) or in the account's own currency otherwise. Prefer manual accounts: on a Plaid-linked account the bank may later sync the same purchase as a second copy that cannot be deduplicated against this row (the response carries a warning when that risk exists).",
  {
    accountId: z.string().uuid(),
    date: z.string().describe("YYYY-MM-DD"),
    amount: z.string().describe('Signed decimal string, e.g. "-12.34" (negative = money out)'),
    merchant: z.string(),
    note: z.string().optional(),
    categoryId: z.string().uuid().optional(),
    categoryName: z.string().optional().describe("Alternative to categoryId, e.g. \"Groceries\""),
    tagIds: z.array(z.string().uuid()).optional().describe("Tags to attach (must already exist)"),
    tagNames: z.array(z.string()).optional().describe("Alternative/addition to tagIds"),
    currency: z.string().optional().describe('ISO code the amount is denominated in, e.g. "USD" on a CAD account; omit when entering in the account\'s own currency'),
  },
  (args) => call("POST", "/actions/create-transaction", { body: args })
);

tool(
  "cedar_update_transaction",
  "Edit a transaction's amount, date, merchant, or note. On Plaid-imported rows amount and date are refused so Cedar's balances never drift from the bank; merchant (a display label — e.g. rename an opaque processor name like \"AWX\" to the real merchant) and note stay editable. A Plaid modification of the row later restores the bank's merchant name. Use cedar_set_category for the category.",
  {
    transactionId: z.string().uuid(),
    amount: z.string().optional().describe('Signed decimal string, e.g. "-12.34"'),
    currency: z.string().optional().describe("ISO code the amount is denominated in; converted into the account's currency, entered figure preserved. Requires amount."),
    date: z.string().optional().describe("YYYY-MM-DD"),
    merchant: z.string().optional(),
    note: z.string().optional(),
  },
  (args) => call("POST", "/actions/update-transaction", { body: args })
);

tool(
  "cedar_delete_transaction",
  "Delete a transaction — destructive, confirm with the user first. If it is one leg of a transfer pair, BOTH legs are deleted (otherwise the surviving leg would mis-state the other account's balance). Deleting a Plaid-imported row makes Cedar's balance diverge from the bank; the response warns when so.",
  { transactionId: z.string().uuid() },
  ({ transactionId }) => call("POST", "/actions/delete-transaction", { body: { transactionId } })
);

tool(
  "cedar_run_categorization",
  "Run the auto-categorization pipeline over existing rows. scope=backlog (default) fills only uncategorized rows; scope=reapply also re-derives rows categorized by automatic layers (never touches manual categorizations).",
  { scope: z.enum(["backlog", "reapply"]).optional() },
  ({ scope }) => call("POST", "/actions/run-categorization", { body: { scope } })
);

const transport = new StdioServerTransport();
await server.connect(transport);

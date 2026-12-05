// Cedar's sync server (docs/sync.md).
//
// A dumb, encrypted mailbox. Each device pushes the rows it changed and pulls
// the rows other devices changed, in the order the server received them. The
// server can't read any of it: row names arrive as HMACs and row contents as
// AES-GCM ciphertext, keyed by a secret that lives only in the user's iCloud
// Keychain. Last writer wins, decided by the `modifiedAt` the device sends.
//
// One server serves everyone who uses Cedar. Each sync key is its own space,
// named by the SHA-256 of the key's auth token: /v1/claim creates it, and a
// request can only ever reach the space of the token it carries. There are
// no accounts or passwords; the key is the account.
//
// Guards, kept deliberately light:
// - a cap on the space one key's records take;
// - a request rate per key, and a rate of new keys per IP address;
// - a cap on how many keys the server takes, and on the database's size,
//   below the free plan's 500 MB.

interface Env {
  DB: D1Database;
  /** Requests per key. See `ratelimits` in wrangler.jsonc. */
  KEY_LIMIT: RateLimit;
  /** New keys per IP address. */
  NEW_KEY_LIMIT: RateLimit;
}

interface RateLimit {
  limit(options: { key: string }): Promise<{ success: boolean }>;
}

interface PushedRecord {
  id: string;
  modifiedAt: number;
  deleted: boolean;
  blob: string;
}

const MAX_PUSH = 200;
const MAX_PULL = 500;
const MAX_BLOB = 256 * 1024;
const MAX_BYTES_PER_KEY = 25 * 1024 * 1024;
const MAX_LEDGERS_PER_KEY = 8;
const MAX_KEYS = 500;
const MAX_DATABASE_BYTES = 450 * 1024 * 1024;
const LEDGER_NAME = /^[A-Za-z0-9._-]{1,64}$/;
const RECORD_ID = /^[0-9a-f]{64}$/;

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    try {
      return await route(request, env);
    } catch (error) {
      if (error instanceof HttpError) return json({ error: error.message }, error.status);
      console.error(error);
      return json({ error: "internal error" }, 500);
    }
  },
};

async function route(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const path = `${request.method} ${url.pathname}`;

  if (path === "GET /") {
    return json({ ok: true, service: "cedar-sync", version: 2 });
  }

  const owner = await bearerHash(request);
  if (!(await env.KEY_LIMIT.limit({ key: owner })).success) throw new HttpError(429, "too many requests");

  switch (path) {
    case "POST /v1/claim":
      return claim(request, env, owner);
    case "GET /v1/ledger":
      return ledgerState(env, owner, ledgerName(url.searchParams.get("ledger")));
    case "POST /v1/reset":
      return reset(env, owner, ledgerName((await body(request)).ledger));
    case "POST /v1/push":
      return push(env, owner, await body(request));
    case "GET /v1/pull":
      return pull(env, owner, url.searchParams);
    default:
      throw new HttpError(404, "not found");
  }
}

// MARK: - Keys

/** Gives a new key its own space, or confirms it has one. */
async function claim(request: Request, env: Env, owner: string): Promise<Response> {
  const known = await env.DB.prepare("SELECT 1 AS known FROM owner WHERE hash = ?").bind(owner).first("known");
  if (known !== null) return json({ claimed: true });

  const address = request.headers.get("CF-Connecting-IP") ?? "unknown";
  if (!(await env.NEW_KEY_LIMIT.limit({ key: address })).success) throw new HttpError(429, "too many requests");
  const keys = await env.DB.prepare("SELECT COUNT(*) AS n FROM owner").first<number>("n");
  if ((keys ?? 0) >= MAX_KEYS) throw new HttpError(507, "server full");

  await env.DB.prepare("INSERT OR IGNORE INTO owner (hash, createdAt) VALUES (?, ?)").bind(owner, Date.now()).run();
  return json({ claimed: true });
}

// MARK: - Ledgers

async function currentEpoch(env: Env, owner: string, ledger: string): Promise<string | null> {
  return env.DB.prepare("SELECT epoch FROM ledger WHERE owner = ? AND name = ?")
    .bind(owner, ledger)
    .first<string>("epoch");
}

/** Which epoch a ledger is on, or null if it was never started. */
async function ledgerState(env: Env, owner: string, ledger: string): Promise<Response> {
  return json({ ledger, epoch: await currentEpoch(env, owner, ledger) });
}

/** Empties a ledger and starts a new epoch: "Start with This Device". */
async function reset(env: Env, owner: string, ledger: string): Promise<Response> {
  const [known, ledgers] = await env.DB.batch<{ n: number }>([
    env.DB.prepare("SELECT 1 AS n FROM owner WHERE hash = ?").bind(owner),
    env.DB.prepare("SELECT COUNT(*) AS n FROM ledger WHERE owner = ? AND name != ?").bind(owner, ledger),
  ]);
  if (known.results.length === 0) throw new HttpError(409, "unclaimed");
  if ((ledgers.results[0]?.n ?? 0) >= MAX_LEDGERS_PER_KEY) throw new HttpError(400, "too many ledgers");

  const epoch = crypto.randomUUID();
  await env.DB.batch([
    env.DB.prepare("DELETE FROM record WHERE owner = ? AND ledger = ?").bind(owner, ledger),
    env.DB.prepare(
      `INSERT INTO ledger (owner, name, epoch) VALUES (?, ?, ?)
       ON CONFLICT (owner, name) DO UPDATE SET epoch = excluded.epoch`,
    ).bind(owner, ledger, epoch),
    // Recount from scratch, which also corrects any drift in the running total.
    env.DB.prepare(
      "UPDATE owner SET bytes = (SELECT COALESCE(SUM(length(blob)), 0) FROM record WHERE owner = ?1) WHERE hash = ?1",
    ).bind(owner),
  ]);
  return json({ ledger, epoch });
}

async function requireEpoch(env: Env, owner: string, ledger: string, epoch: unknown): Promise<void> {
  const current = await currentEpoch(env, owner, ledger);
  if (current === null) throw new HttpError(404, "no such ledger");
  if (current !== epoch) throw new HttpError(409, "epoch");
}

// MARK: - Push and pull

/**
 * Stores what a device changed. A record replaces the stored one only if it
 * is at least as new (last writer wins); either way the device learns which
 * were taken, and a refused one reaches it as the newer version on its next
 * pull.
 */
async function push(env: Env, owner: string, input: any): Promise<Response> {
  const ledger = ledgerName(input.ledger);
  await requireEpoch(env, owner, ledger, input.epoch);
  const records = validRecords(input.records);
  if (records.length === 0) return json({ accepted: [] });

  // What this key already uses, and what the records being replaced take.
  const [usage, existing] = await env.DB.batch<{ id: string; n: number }>([
    env.DB.prepare("SELECT hash AS id, bytes AS n FROM owner WHERE hash = ?").bind(owner),
    env.DB.prepare(
      `SELECT id, length(blob) AS n FROM record
       WHERE owner = ?1 AND ledger = ?2 AND id IN (SELECT value FROM json_each(?3))`,
    ).bind(owner, ledger, JSON.stringify(records.map((r) => r.id))),
  ]);
  const used = usage.results[0]?.n ?? 0;
  const before = new Map(existing.results.map((r) => [r.id, r.n]));
  const growth = records.reduce((sum, r) => sum + r.blob.length - (before.get(r.id) ?? 0), 0);
  // A push that frees space (deletions, smaller rows) is always let through.
  if (growth > 0) {
    if (used + growth > MAX_BYTES_PER_KEY) throw new HttpError(413, "storage full");
    if ((usage.meta.size_after ?? 0) > MAX_DATABASE_BYTES) throw new HttpError(507, "server full");
  }

  // Take a block of feed positions in the same transaction as the writes, so
  // positions are unique and ordered by commit.
  const n = records.length;
  const statements = [
    env.DB.prepare("UPDATE meta SET value = CAST(value AS INTEGER) + ? WHERE key = 'seq'").bind(n),
    ...records.map((record, i) =>
      env.DB.prepare(
        `INSERT INTO record (owner, ledger, id, seq, modifiedAt, deleted, blob)
         VALUES (?1, ?2, ?3, (SELECT CAST(value AS INTEGER) FROM meta WHERE key = 'seq') - ?4, ?5, ?6, ?7)
         ON CONFLICT (owner, ledger, id) DO UPDATE SET
           seq = excluded.seq, modifiedAt = excluded.modifiedAt,
           deleted = excluded.deleted, blob = excluded.blob
         WHERE excluded.modifiedAt >= record.modifiedAt`,
      ).bind(owner, ledger, record.id, n - 1 - i, record.modifiedAt, record.deleted ? 1 : 0, record.blob),
    ),
  ];
  const results = await env.DB.batch(statements);
  const taken = records.filter((_, i) => (results[i + 1].meta.changes ?? 0) > 0);

  const delta = taken.reduce((sum, r) => sum + r.blob.length - (before.get(r.id) ?? 0), 0);
  if (delta !== 0) {
    await env.DB.prepare("UPDATE owner SET bytes = MAX(bytes + ?, 0) WHERE hash = ?").bind(delta, owner).run();
  }
  return json({ accepted: taken.map((r) => r.id) });
}

/** Everything in a ledger after feed position `since`, oldest first. */
async function pull(env: Env, owner: string, params: URLSearchParams): Promise<Response> {
  const ledger = ledgerName(params.get("ledger"));
  await requireEpoch(env, owner, ledger, params.get("epoch"));
  const since = Number(params.get("since") ?? "0");
  if (!Number.isSafeInteger(since) || since < 0) throw new HttpError(400, "bad since");
  const limit = Math.min(Number(params.get("limit") ?? MAX_PULL) || MAX_PULL, MAX_PULL);

  const { results } = await env.DB.prepare(
    `SELECT id, seq, modifiedAt, deleted, blob FROM record
     WHERE owner = ? AND ledger = ? AND seq > ? ORDER BY seq LIMIT ?`,
  )
    .bind(owner, ledger, since, limit)
    .all<{ id: string; seq: number; modifiedAt: number; deleted: number; blob: string }>();

  const records = results.map((r) => ({ ...r, deleted: r.deleted === 1 }));
  const cursor = records.length > 0 ? records[records.length - 1].seq : since;
  return json({ records, cursor, more: records.length === limit });
}

// MARK: - Input

function validRecords(value: unknown): PushedRecord[] {
  if (!Array.isArray(value) || value.length > MAX_PUSH) {
    throw new HttpError(400, `records must be an array of at most ${MAX_PUSH}`);
  }
  const ids = new Set<string>();
  return value.map((r: any) => {
    if (
      typeof r !== "object" || r === null ||
      typeof r.id !== "string" || !RECORD_ID.test(r.id) || ids.has(r.id) ||
      !Number.isSafeInteger(r.modifiedAt) ||
      typeof r.deleted !== "boolean" ||
      typeof r.blob !== "string" || r.blob.length > MAX_BLOB
    ) {
      throw new HttpError(400, "bad record");
    }
    ids.add(r.id);
    return r as PushedRecord;
  });
}

function ledgerName(value: unknown): string {
  if (typeof value !== "string" || !LEDGER_NAME.test(value)) throw new HttpError(400, "bad ledger name");
  return value;
}

async function body(request: Request): Promise<any> {
  try {
    return await request.json();
  } catch {
    throw new HttpError(400, "body must be JSON");
  }
}

/** The key's space: the SHA-256 of its auth token. */
async function bearerHash(request: Request): Promise<string> {
  const header = request.headers.get("Authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (token.length < 32) throw new HttpError(401, "missing token");
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// MARK: - Output

class HttpError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

function json(value: unknown, status = 200): Response {
  return new Response(JSON.stringify(value), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

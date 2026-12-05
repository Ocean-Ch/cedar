// Cedar's sync server (docs/sync.md).
//
// A dumb, encrypted mailbox. Each device pushes the rows it changed and pulls
// the rows other devices changed, in the order the server received them. The
// server can't read any of it: row names arrive as HMACs and row contents as
// AES-GCM ciphertext, keyed by a secret that lives only in the user's iCloud
// Keychain. Last writer wins, decided by the `modifiedAt` the device sends.
//
// One server serves one person. The first device to call /v1/claim sets the
// auth token; every later request must carry the same token.

interface Env {
  DB: D1Database;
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
    return json({ ok: true, service: "cedar-sync", version: 1 });
  }

  const tokenHash = await bearerHash(request);
  const stored = await env.DB.prepare("SELECT value FROM meta WHERE key = 'auth'").first<string>("value");

  if (path === "POST /v1/claim") {
    if (stored === null) {
      // INSERT OR IGNORE: two devices racing to claim can't both win.
      await env.DB.prepare("INSERT OR IGNORE INTO meta (key, value) VALUES ('auth', ?)").bind(tokenHash).run();
      const winner = await env.DB.prepare("SELECT value FROM meta WHERE key = 'auth'").first<string>("value");
      if (winner !== tokenHash) throw new HttpError(403, "this server belongs to another ledger");
      return json({ claimed: true });
    }
    if (stored !== tokenHash) throw new HttpError(403, "this server belongs to another ledger");
    return json({ claimed: true });
  }

  if (stored === null) throw new HttpError(409, "unclaimed");
  if (stored !== tokenHash) throw new HttpError(401, "unauthorized");

  switch (path) {
    case "GET /v1/ledger":
      return ledgerState(env, ledgerName(url.searchParams.get("ledger")));
    case "POST /v1/reset":
      return reset(env, ledgerName((await body(request)).ledger));
    case "POST /v1/push":
      return push(env, await body(request));
    case "GET /v1/pull":
      return pull(env, url.searchParams);
    default:
      throw new HttpError(404, "not found");
  }
}

// MARK: - Ledgers

async function currentEpoch(env: Env, ledger: string): Promise<string | null> {
  return env.DB.prepare("SELECT epoch FROM ledger WHERE name = ?").bind(ledger).first<string>("epoch");
}

/** Whether a ledger exists yet, and which epoch it is on. */
async function ledgerState(env: Env, ledger: string): Promise<Response> {
  const epoch = await currentEpoch(env, ledger);
  const count = await env.DB.prepare("SELECT COUNT(*) AS n FROM record WHERE ledger = ? AND deleted = 0")
    .bind(ledger)
    .first<number>("n");
  return json({ ledger, epoch, records: count ?? 0 });
}

/** Empties a ledger and starts a new epoch: "Start with This Device". */
async function reset(env: Env, ledger: string): Promise<Response> {
  const epoch = crypto.randomUUID();
  await env.DB.batch([
    env.DB.prepare("DELETE FROM record WHERE ledger = ?").bind(ledger),
    env.DB.prepare(
      "INSERT INTO ledger (name, epoch) VALUES (?, ?) ON CONFLICT(name) DO UPDATE SET epoch = excluded.epoch",
    ).bind(ledger, epoch),
  ]);
  return json({ ledger, epoch });
}

async function requireEpoch(env: Env, ledger: string, epoch: unknown): Promise<void> {
  const current = await currentEpoch(env, ledger);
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
async function push(env: Env, input: any): Promise<Response> {
  const ledger = ledgerName(input.ledger);
  await requireEpoch(env, ledger, input.epoch);
  const records = validRecords(input.records);
  if (records.length === 0) return json({ accepted: [] });

  // Take a block of feed positions in the same transaction as the writes, so
  // positions are unique and ordered by commit.
  const n = records.length;
  const statements = [
    env.DB.prepare("UPDATE meta SET value = CAST(value AS INTEGER) + ? WHERE key = 'seq'").bind(n),
    ...records.map((record, i) =>
      env.DB.prepare(
        `INSERT INTO record (ledger, id, seq, modifiedAt, deleted, blob)
         VALUES (?1, ?2, (SELECT CAST(value AS INTEGER) FROM meta WHERE key = 'seq') - ?3, ?4, ?5, ?6)
         ON CONFLICT (ledger, id) DO UPDATE SET
           seq = excluded.seq, modifiedAt = excluded.modifiedAt,
           deleted = excluded.deleted, blob = excluded.blob
         WHERE excluded.modifiedAt >= record.modifiedAt`,
      ).bind(ledger, record.id, n - 1 - i, record.modifiedAt, record.deleted ? 1 : 0, record.blob),
    ),
  ];
  const results = await env.DB.batch(statements);
  const accepted = records.filter((_, i) => (results[i + 1].meta.changes ?? 0) > 0).map((r) => r.id);
  return json({ accepted });
}

/** Everything in a ledger after feed position `since`, oldest first. */
async function pull(env: Env, params: URLSearchParams): Promise<Response> {
  const ledger = ledgerName(params.get("ledger"));
  await requireEpoch(env, ledger, params.get("epoch"));
  const since = Number(params.get("since") ?? "0");
  if (!Number.isSafeInteger(since) || since < 0) throw new HttpError(400, "bad since");
  const limit = Math.min(Number(params.get("limit") ?? MAX_PULL) || MAX_PULL, MAX_PULL);

  const { results } = await env.DB.prepare(
    `SELECT id, seq, modifiedAt, deleted, blob FROM record
     WHERE ledger = ? AND seq > ? ORDER BY seq LIMIT ?`,
  )
    .bind(ledger, since, limit)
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
  return value.map((r: any) => {
    if (
      typeof r !== "object" || r === null ||
      typeof r.id !== "string" || !RECORD_ID.test(r.id) ||
      !Number.isSafeInteger(r.modifiedAt) ||
      typeof r.deleted !== "boolean" ||
      typeof r.blob !== "string" || r.blob.length > MAX_BLOB
    ) {
      throw new HttpError(400, "bad record");
    }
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

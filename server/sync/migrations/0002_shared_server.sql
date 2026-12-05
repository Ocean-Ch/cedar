-- One server, many people. 0001 made the server one person's: the first
-- device to claim it owned it. Now each sync key gets its own space, named by
-- the SHA-256 of the key's auth token, and anyone with Cedar can use the same
-- server without seeing anyone else's records.
--
-- No one had synced when this shipped, so `record` and `ledger` were empty
-- and are recreated rather than migrated.
DROP TABLE record;
DROP TABLE ledger;
DELETE FROM meta WHERE key = 'auth';

-- One row per sync key. `bytes` is the space its records take, kept up to
-- date by each push and recounted on each reset, for the per-key cap.
CREATE TABLE owner (
    hash      TEXT    PRIMARY KEY,         -- SHA-256 hex of the auth token
    createdAt INTEGER NOT NULL,            -- ms since 1970
    bytes     INTEGER NOT NULL DEFAULT 0
);

-- One row per synced Cedar row, per ledger, per key. The server never sees
-- what a row holds: `id` is an HMAC of the row's name and `blob` is AES-GCM
-- ciphertext, both keyed by a secret only that person's devices have.
CREATE TABLE record (
    owner      TEXT    NOT NULL,           -- owner.hash
    ledger     TEXT    NOT NULL,           -- "Ledger-production", "Ledger-mock", ...
    id         TEXT    NOT NULL,           -- hex HMAC of the row's name
    seq        INTEGER NOT NULL,           -- position in the change feed
    modifiedAt INTEGER NOT NULL,           -- ms since 1970, last writer wins
    deleted    INTEGER NOT NULL DEFAULT 0, -- 1 = tombstone
    blob       TEXT    NOT NULL,           -- base64 ciphertext
    PRIMARY KEY (owner, ledger, id)
);
CREATE INDEX record_feed ON record (owner, ledger, seq);

-- A ledger's epoch changes when a device replaces it ("Start with This
-- Device"). A device still on the old epoch is told so instead of mixing the
-- two ledgers.
CREATE TABLE ledger (
    owner TEXT NOT NULL,
    name  TEXT NOT NULL,
    epoch TEXT NOT NULL,
    PRIMARY KEY (owner, name)
);

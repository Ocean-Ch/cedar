-- One row per synced Cedar row, per ledger. The server never sees what a row
-- holds: `id` is an HMAC of the row's name and `blob` is AES-GCM ciphertext,
-- both keyed by a secret only the user's devices have (iCloud Keychain).
CREATE TABLE record (
    ledger     TEXT    NOT NULL,           -- "Ledger-production", "Ledger-mock", ...
    id         TEXT    NOT NULL,           -- hex HMAC of the row's name
    seq        INTEGER NOT NULL,           -- position in the change feed
    modifiedAt INTEGER NOT NULL,           -- ms since 1970, last writer wins
    deleted    INTEGER NOT NULL DEFAULT 0, -- 1 = tombstone
    blob       TEXT    NOT NULL,           -- base64 ciphertext
    PRIMARY KEY (ledger, id)
);
CREATE INDEX record_feed ON record (ledger, seq);

-- `auth`: SHA-256 of the devices' auth token, set by the first /v1/claim.
-- `seq`: the change-feed counter. It only ever goes up, even across resets,
-- so a device's "everything after N" never skips a row.
CREATE TABLE meta (
    key   TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
INSERT INTO meta (key, value) VALUES ('seq', '0');

-- A ledger's epoch changes when a device replaces it ("Start with This
-- Device"). A device still on the old epoch is told so instead of mixing the
-- two ledgers.
CREATE TABLE ledger (
    name  TEXT PRIMARY KEY,
    epoch TEXT NOT NULL
);

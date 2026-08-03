-- Everything the panel manages.
--
-- Apply once, against the remote database:
--   npx wrangler d1 execute daftar-panel --remote --file=schema.sql
--
-- Safe to run again: every statement is IF NOT EXISTS. If you already applied
-- the first version of this file, which had a single flat `licences` table, run
-- migrate-from-v1.sql afterwards to carry those rows across.

-- A person. One customer may hold several subscriptions -- a second shop, a
-- son's phone, a handset replaced without restoring a backup.
CREATE TABLE IF NOT EXISTS customers (
  id         TEXT PRIMARY KEY,
  name       TEXT NOT NULL DEFAULT '',
  phone      TEXT NOT NULL DEFAULT '',
  city       TEXT NOT NULL DEFAULT '',
  note       TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

-- One ledger's activation. The licence_id is the subscription number the app
-- generates and shows the user; the key is the signature over it.
--
-- The key is stored so a customer who lost the message can be sent the same one
-- rather than a second. Ed25519 is deterministic, so re-issuing produces an
-- identical string anyway -- reading it back is just faster and leaves no doubt.
CREATE TABLE IF NOT EXISTS subscriptions (
  licence_id  TEXT PRIMARY KEY,
  customer_id TEXT REFERENCES customers (id) ON DELETE SET NULL,
  licence_key TEXT NOT NULL,
  note        TEXT NOT NULL DEFAULT '',
  -- Bookkeeping only. The app verifies offline and never contacts this server,
  -- so 'revoked' records what you decided -- it does not disable a copy.
  status      TEXT NOT NULL DEFAULT 'active',
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL
);

-- What you actually shipped, so "which build does this customer have?" is
-- answerable months later, when the answer matters and memory does not.
CREATE TABLE IF NOT EXISTS releases (
  id           TEXT PRIMARY KEY,
  version      TEXT NOT NULL,
  version_code INTEGER NOT NULL DEFAULT 0,
  released_at  TEXT NOT NULL,
  free_entries INTEGER NOT NULL DEFAULT 100,
  obfuscated   INTEGER NOT NULL DEFAULT 1,
  symbols_path TEXT NOT NULL DEFAULT '',
  notes        TEXT NOT NULL DEFAULT '',
  created_at   TEXT NOT NULL
);

-- Append-only. Nothing in the panel edits or deletes these; they are the record
-- of what was done, which is worth having precisely when something looks wrong.
CREATE TABLE IF NOT EXISTS activity (
  id      TEXT PRIMARY KEY,
  at      TEXT NOT NULL,
  action  TEXT NOT NULL,
  subject TEXT NOT NULL DEFAULT '',
  detail  TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS subscriptions_customer ON subscriptions (customer_id);
CREATE INDEX IF NOT EXISTS subscriptions_created ON subscriptions (created_at DESC);
CREATE INDEX IF NOT EXISTS customers_name ON customers (name);
CREATE INDEX IF NOT EXISTS releases_released ON releases (released_at DESC);
CREATE INDEX IF NOT EXISTS activity_at ON activity (at DESC);

-- Every phone that has opened the app and could reach the network.
--
-- Written by the app itself through the one public endpoint, POST /api/hello.
-- It carries the subscription number the app already shows its own user, the
-- version, and how much of the free allowance has been spent -- and nothing
-- whatever about the ledger. No names, no amounts, no accounts. A leak of this
-- server must not be a leak of anybody's debts.
--
-- A floor, not a total: a phone that never has a connection never appears here.
CREATE TABLE IF NOT EXISTS installs (
  licence_id TEXT PRIMARY KEY,
  version    TEXT NOT NULL DEFAULT '',
  -- debug, profile or release. Separates your own phone and a tester's from a
  -- customer's, and a debug build is a different thing to get a report from.
  build_mode TEXT NOT NULL DEFAULT '',
  platform   TEXT NOT NULL DEFAULT '',
  -- ANDROID_ID and the handset's model name. The device id is what stops a
  -- reinstall looking like a second customer: it survives one, the subscription
  -- number does not. Scoped to this app's signing key, so it matches nothing
  -- outside this project, and it decides nothing -- activation is still checked
  -- against the subscription number alone.
  device_id   TEXT NOT NULL DEFAULT '',
  device_name TEXT NOT NULL DEFAULT '',
  -- Only the address the user themselves connected for Drive.
  google_email TEXT NOT NULL DEFAULT '',
  activated  INTEGER NOT NULL DEFAULT 0,
  entries    INTEGER NOT NULL DEFAULT 0,
  free_limit INTEGER NOT NULL DEFAULT 0,
  first_seen TEXT NOT NULL,
  last_seen  TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS installs_last_seen ON installs (last_seen DESC);
CREATE INDEX IF NOT EXISTS installs_device ON installs (device_id);
CREATE INDEX IF NOT EXISTS installs_email ON installs (google_email);

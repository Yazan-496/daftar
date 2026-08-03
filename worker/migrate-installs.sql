-- Columns the installs table gained after it was first created.
--
--   npx wrangler d1 execute daftar-panel --remote --file=migrate-installs.sql
--
-- schema.sql cannot do this. Its statements are CREATE TABLE IF NOT EXISTS, so
-- a database whose `installs` predates these columns is left exactly as it was
-- and every insert naming them fails -- silently, because /api/hello swallows
-- its errors so a broken panel can never disturb the app.
--
-- Run once. Re-running fails with "duplicate column name", which is harmless
-- and means the work was already done.

ALTER TABLE installs ADD COLUMN build_mode TEXT NOT NULL DEFAULT '';
ALTER TABLE installs ADD COLUMN platform TEXT NOT NULL DEFAULT '';
ALTER TABLE installs ADD COLUMN device_id TEXT NOT NULL DEFAULT '';
ALTER TABLE installs ADD COLUMN device_name TEXT NOT NULL DEFAULT '';
ALTER TABLE installs ADD COLUMN google_email TEXT NOT NULL DEFAULT '';

CREATE INDEX IF NOT EXISTS installs_device ON installs (device_id);
CREATE INDEX IF NOT EXISTS installs_email ON installs (google_email);

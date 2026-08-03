-- Carries rows from the first version of the schema, which had one flat
-- `licences` table, into customers + subscriptions.
--
-- Only needed if you applied the earlier schema.sql before this one:
--   npx wrangler d1 execute daftar-panel --remote --file=migrate-from-v1.sql
--
-- Each old row becomes a customer (named from whatever was recorded) and a
-- subscription pointing at it. Running it twice changes nothing: both inserts
-- are OR IGNORE on the primary key.

INSERT OR IGNORE INTO customers (id, name, phone, city, note, created_at, updated_at)
SELECT
  'c-' || licence_id,
  CASE WHEN customer = '' THEN 'بدون اسم' ELSE customer END,
  phone,
  '',
  '',
  created_at,
  updated_at
FROM licences;

INSERT OR IGNORE INTO subscriptions
  (licence_id, customer_id, licence_key, note, status, created_at, updated_at)
SELECT
  licence_id,
  'c-' || licence_id,
  licence_key,
  note,
  status,
  created_at,
  updated_at
FROM licences;

-- The old table is left in place rather than dropped. Check the panel shows
-- what you expect first, then remove it by hand:
--   npx wrangler d1 execute daftar-panel --remote --command "DROP TABLE licences"

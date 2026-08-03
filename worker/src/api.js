// Every JSON endpoint the panel calls.
//
// Deliberately separate from routing and from the UI: the front end is a
// detached React app that only speaks to these, which is what made swapping the
// hand-written panel for React a change to one folder rather than to the
// signing, the storage, or the session.

import { normalise, publicKeyOf, signLicence, verifyLicence } from './crypto.js';

const now = () => new Date().toISOString();
const id = () => crypto.randomUUID();
const text = (value) => String(value ?? '').trim();

export const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  });

/**
 * Records what was done. Best-effort: a failure to write the log must never
 * fail the thing being logged, because the log is a convenience and issuing a
 * customer's key is not.
 */
async function log(env, action, subject, detail = '') {
  try {
    await env.DB.prepare(
      'INSERT INTO activity (id, at, action, subject, detail) VALUES (?1, ?2, ?3, ?4, ?5)',
    )
      .bind(id(), now(), action, text(subject), text(detail))
      .run();
  } catch {
    // Nothing to do about it, and nothing worth failing over.
  }
}

const all = async (statement) => (await statement.all()).results ?? [];

export async function handleApi(request, env, path) {
  const url = new URL(request.url);
  const body =
    request.method === 'POST' ? await request.json().catch(() => ({})) : {};
  const route = `${request.method} ${path}`;

  switch (route) {
    // ------------------------------------------------------------- overview

    case 'GET /api/overview': {
      const [subs, customers, releases, recent, installs] = await Promise.all([
        all(env.DB.prepare('SELECT status, created_at FROM subscriptions')),
        env.DB.prepare('SELECT COUNT(*) AS n FROM customers').first(),
        all(
          env.DB.prepare(
            'SELECT * FROM releases ORDER BY released_at DESC LIMIT 1',
          ),
        ),
        all(env.DB.prepare('SELECT * FROM activity ORDER BY at DESC LIMIT 8')),
        all(
          env.DB.prepare(
            'SELECT activated, entries, free_limit, last_seen FROM installs',
          ),
        ),
      ]);

      // Who is close enough to the limit to be worth a key before they ask.
      // Eight tenths, so there is room to reach them before they are stopped.
      const nearLimit = installs.filter(
        (row) =>
          !row.activated && row.free_limit > 0 && row.entries >= row.free_limit * 0.8,
      ).length;
      const monthAgo = Date.now() - 30 * 24 * 60 * 60 * 1000;

      // Grouped in Dart-free JS rather than SQL: the whole table is a few
      // hundred rows at most, and one pass here beats three round trips.
      const byMonth = {};
      for (const row of subs) {
        const month = String(row.created_at).slice(0, 7);
        byMonth[month] = (byMonth[month] ?? 0) + 1;
      }

      return json({
        subscriptions: subs.length,
        active: subs.filter((s) => s.status !== 'revoked').length,
        revoked: subs.filter((s) => s.status === 'revoked').length,
        customers: customers?.n ?? 0,
        installs: installs.length,
        activeInstalls: installs.filter(
          (row) => new Date(row.last_seen).getTime() > monthAgo,
        ).length,
        nearLimit,
        latestRelease: releases[0] ?? null,
        byMonth: Object.entries(byMonth)
          .sort(([a], [b]) => a.localeCompare(b))
          .slice(-12)
          .map(([month, count]) => ({ month, count })),
        recent,
      });
    }

    // -------------------------------------------------------------- installs

    case 'GET /api/installs': {
      // The newest release, so the list can say which phones are behind rather
      // than only which version they are on.
      const newest = await env.DB.prepare(
        'SELECT version FROM releases ORDER BY released_at DESC, version DESC LIMIT 1',
      ).first();

      // Joined against subscriptions so a phone that has already been given a
      // key is visibly not one to chase.
      return json({
        latestVersion: newest?.version ?? '',
        installs: await all(
          env.DB.prepare(
            `SELECT i.*,
                    s.licence_key IS NOT NULL AS issued,
                    c.name AS customer_name,
                    -- How many other handsets report the same Google address.
                    -- Not merged: one account on two phones is two phones, and
                    -- collapsing them would hide a real second install. Counted
                    -- so the panel can say so and leave the judgement to you.
                    (SELECT COUNT(*) FROM installs e
                      WHERE e.google_email <> ''
                        AND e.google_email = i.google_email) AS same_email
               FROM installs i
               LEFT JOIN subscriptions s ON s.licence_id = i.licence_id
               LEFT JOIN customers c ON c.id = s.customer_id
              ORDER BY i.last_seen DESC LIMIT 500`,
          ),
        ),
      });
    }

    case 'POST /api/installs/delete': {
      await env.DB.prepare('DELETE FROM installs WHERE licence_id = ?1')
        .bind(normalise(body.licenceId))
        .run();
      await log(env, 'install.delete', normalise(body.licenceId));
      return json({ ok: true });
    }

    // ------------------------------------------------------------ customers

    case 'GET /api/customers': {
      const search = url.searchParams.get('q')?.trim() ?? '';
      const like = `%${search}%`;
      const rows = await all(
        search
          ? env.DB.prepare(
              `SELECT c.*, COUNT(s.licence_id) AS subscriptions
                 FROM customers c LEFT JOIN subscriptions s ON s.customer_id = c.id
                WHERE c.name LIKE ?1 OR c.phone LIKE ?1 OR c.city LIKE ?1 OR c.note LIKE ?1
                GROUP BY c.id ORDER BY c.updated_at DESC LIMIT 500`,
            ).bind(like)
          : env.DB.prepare(
              `SELECT c.*, COUNT(s.licence_id) AS subscriptions
                 FROM customers c LEFT JOIN subscriptions s ON s.customer_id = c.id
                GROUP BY c.id ORDER BY c.updated_at DESC LIMIT 500`,
            ),
      );
      return json({ customers: rows });
    }

    case 'POST /api/customers/save': {
      const name = text(body.name);
      if (!name) return json({ error: 'اسم العميل مطلوب' }, 400);

      const customerId = text(body.id) || id();
      const stamp = now();
      await env.DB.prepare(
        `INSERT INTO customers (id, name, phone, city, note, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?6)
         ON CONFLICT(id) DO UPDATE SET
           name = excluded.name, phone = excluded.phone,
           city = excluded.city, note = excluded.note,
           updated_at = excluded.updated_at`,
      )
        .bind(customerId, name, text(body.phone), text(body.city), text(body.note), stamp)
        .run();

      await log(env, text(body.id) ? 'customer.update' : 'customer.create', name);
      return json({ id: customerId });
    }

    case 'POST /api/customers/delete': {
      const customerId = text(body.id);
      // Subscriptions survive, unattached. Deleting a customer must not quietly
      // destroy the record of a key that is still working on somebody's phone.
      await env.DB.prepare('DELETE FROM customers WHERE id = ?1').bind(customerId).run();
      await log(env, 'customer.delete', customerId);
      return json({ ok: true });
    }

    // -------------------------------------------------------- subscriptions

    case 'GET /api/subscriptions': {
      const search = url.searchParams.get('q')?.trim() ?? '';
      const customerId = url.searchParams.get('customerId')?.trim() ?? '';
      const like = `%${search}%`;

      let statement;
      if (customerId) {
        statement = env.DB.prepare(
          `SELECT s.*, c.name AS customer_name, c.phone AS customer_phone
             FROM subscriptions s LEFT JOIN customers c ON c.id = s.customer_id
            WHERE s.customer_id = ?1 ORDER BY s.created_at DESC`,
        ).bind(customerId);
      } else if (search) {
        statement = env.DB.prepare(
          `SELECT s.*, c.name AS customer_name, c.phone AS customer_phone
             FROM subscriptions s LEFT JOIN customers c ON c.id = s.customer_id
            WHERE s.licence_id LIKE ?1 OR s.note LIKE ?1
               OR c.name LIKE ?1 OR c.phone LIKE ?1
            ORDER BY s.created_at DESC LIMIT 500`,
        ).bind(like);
      } else {
        statement = env.DB.prepare(
          `SELECT s.*, c.name AS customer_name, c.phone AS customer_phone
             FROM subscriptions s LEFT JOIN customers c ON c.id = s.customer_id
            ORDER BY s.created_at DESC LIMIT 500`,
        );
      }
      return json({ subscriptions: await all(statement) });
    }

    case 'POST /api/subscriptions/issue': {
      const licenceId = normalise(body.licenceId);
      if (!licenceId) return json({ error: 'رقم الاشتراك مطلوب' }, 400);

      const licenceKey = await signLicence(env.LICENCE_PRIVATE_KEY, licenceId);
      const stamp = now();

      // One row per subscription. Issuing again for the same number is the
      // ordinary case -- a customer who lost the message -- and produces the
      // identical key, so it updates rather than duplicating.
      await env.DB.prepare(
        `INSERT INTO subscriptions
           (licence_id, customer_id, licence_key, note, status, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, 'active', ?5, ?5)
         ON CONFLICT(licence_id) DO UPDATE SET
           customer_id = COALESCE(NULLIF(excluded.customer_id, ''), subscriptions.customer_id),
           note = excluded.note,
           updated_at = excluded.updated_at`,
      )
        .bind(licenceId, text(body.customerId), licenceKey, text(body.note), stamp)
        .run();

      await log(env, 'licence.issue', licenceId, text(body.note));
      return json({ licenceId, licenceKey });
    }

    case 'POST /api/subscriptions/update': {
      const licenceId = normalise(body.licenceId);
      if (!licenceId) return json({ error: 'رقم الاشتراك مطلوب' }, 400);
      const status = body.status === 'revoked' ? 'revoked' : 'active';
      await env.DB.prepare(
        `UPDATE subscriptions
            SET customer_id = ?2, note = ?3, status = ?4, updated_at = ?5
          WHERE licence_id = ?1`,
      )
        .bind(licenceId, text(body.customerId) || null, text(body.note), status, now())
        .run();
      await log(env, `licence.${status}`, licenceId);
      return json({ ok: true });
    }

    case 'POST /api/subscriptions/delete': {
      const licenceId = normalise(body.licenceId);
      await env.DB.prepare('DELETE FROM subscriptions WHERE licence_id = ?1')
        .bind(licenceId)
        .run();
      await log(env, 'licence.delete', licenceId);
      return json({ ok: true });
    }

    case 'POST /api/verify': {
      const licenceId = normalise(body.licenceId);
      const licenceKey = normalise(body.licenceKey);
      if (!licenceId || !licenceKey) return json({ error: 'أدخل الرقم والمفتاح' }, 400);
      return json({
        valid: await verifyLicence(env.LICENCE_PRIVATE_KEY, licenceId, licenceKey),
      });
    }

    // ------------------------------------------------------------- releases

    case 'GET /api/releases':
      return json({
        releases: await all(
          env.DB.prepare('SELECT * FROM releases ORDER BY released_at DESC LIMIT 200'),
        ),
      });

    case 'POST /api/releases/save': {
      const version = text(body.version);
      if (!version) return json({ error: 'رقم الإصدار مطلوب' }, 400);

      const releaseId = text(body.id) || id();
      await env.DB.prepare(
        `INSERT INTO releases
           (id, version, version_code, released_at, free_entries, obfuscated,
            symbols_path, notes, created_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
         ON CONFLICT(id) DO UPDATE SET
           version = excluded.version, version_code = excluded.version_code,
           released_at = excluded.released_at, free_entries = excluded.free_entries,
           obfuscated = excluded.obfuscated, symbols_path = excluded.symbols_path,
           notes = excluded.notes`,
      )
        .bind(
          releaseId,
          version,
          Number(body.versionCode) || 0,
          text(body.releasedAt) || now().slice(0, 10),
          Number(body.freeEntries) || 100,
          body.obfuscated ? 1 : 0,
          text(body.symbolsPath),
          text(body.notes),
          now(),
        )
        .run();

      await log(env, text(body.id) ? 'release.update' : 'release.create', version);
      return json({ id: releaseId });
    }

    case 'POST /api/releases/delete': {
      await env.DB.prepare('DELETE FROM releases WHERE id = ?1').bind(text(body.id)).run();
      await log(env, 'release.delete', text(body.id));
      return json({ ok: true });
    }

    // ------------------------------------------------------------- activity

    case 'GET /api/activity':
      return json({
        activity: await all(
          env.DB.prepare('SELECT * FROM activity ORDER BY at DESC LIMIT 300'),
        ),
      });

    // --------------------------------------------------------- server state

    // Signs a fixed string and verifies it, and reports the public key the
    // stored secret actually produces. The one call worth making after any
    // deploy: it proves this Worker issues keys the app will accept.
    case 'GET /api/self-test': {
      const probe = 'self-test';
      const key = await signLicence(env.LICENCE_PRIVATE_KEY, probe);
      return json({
        ok: await verifyLicence(env.LICENCE_PRIVATE_KEY, probe, key),
        publicKey: await publicKeyOf(env.LICENCE_PRIVATE_KEY),
      });
    }

    default:
      return json({ error: 'not found' }, 404);
  }
}

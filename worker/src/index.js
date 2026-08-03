// Licence panel for دفتر الحسابات, on Cloudflare Workers.
//
//   /api/*   JSON, session-cookie authenticated (see api.js)
//   /*       the React panel, served from panel/dist as static assets
//
// Records live in D1, the signing key lives in a Worker secret, and neither is
// ever sent to the browser. See README.md for first-time setup.

import { constantTimeEquals, issueSession, sessionIsValid } from './crypto.js';
import { handleApi, json } from './api.js';

const COOKIE = 'daftar_session';
const DAYS = 14;

const cookieValue = (request, name) => {
  const header = request.headers.get('cookie') ?? '';
  for (const part of header.split(';')) {
    const [key, ...rest] = part.trim().split('=');
    if (key === name) return rest.join('=');
  }
  return null;
};

/** Names every missing secret at once rather than failing on the first. */
function missingConfiguration(env) {
  const missing = [];
  if (!env.LICENCE_PRIVATE_KEY) missing.push('LICENCE_PRIVATE_KEY');
  if (!env.ADMIN_PASSWORD) missing.push('ADMIN_PASSWORD');
  if (!env.SESSION_SECRET) missing.push('SESSION_SECRET');
  if (!env.DB) missing.push('DB (the D1 binding)');
  if (!env.ASSETS) missing.push('ASSETS (run `npm run build` first)');
  return missing;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, '') || '/';

    const missing = missingConfiguration(env);
    if (missing.length) {
      return new Response(
        `Not configured yet.\n\nMissing: ${missing.join(', ')}\n\nSee worker/README.md.`,
        { status: 503, headers: { 'content-type': 'text/plain; charset=utf-8' } },
      );
    }

    if (path.startsWith('/api/')) return api(request, env, path);

    // Everything else is the panel. It renders its own login screen when the
    // session call comes back 401, so there is no server-rendered login page
    // and no redirect to get wrong.
    const response = await env.ASSETS.fetch(request);
    return harden(response);
  },
};

/**
 * Headers for the panel itself.
 *
 * The bundle is served from this origin as real files, so scripts and styles
 * need no `unsafe-inline` — the policy can name `self` and nothing else, and
 * `default-src 'none'` holds for everything the page does not use.
 */
function harden(response) {
  const headers = new Headers(response.headers);
  headers.set(
    'content-security-policy',
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; " +
      "connect-src 'self'; font-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
  );
  headers.set('referrer-policy', 'no-referrer');
  headers.set('x-content-type-options', 'nosniff');
  headers.set('x-frame-options', 'DENY');
  return new Response(response.body, { status: response.status, headers });
}

/** A subscription number is a UUID and nothing else is accepted as one. */
const isUuid = (value) =>
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
    String(value ?? ''),
  );

async function api(request, env, path) {
  // The one endpoint the app itself calls, and the only one that works without
  // a password: a phone in another city has no way to log in.
  //
  // Write-only and shape-checked. It cannot read anything back, and a body that
  // is not a subscription number is dropped — that is the whole of the defence,
  // and it is worth being clear that it is a low fence: anyone who reads the
  // APK can post a made-up number. What it protects is a table of counts, not
  // anyone's ledger, and nothing here grants or withholds access to the app.
  if (path === '/api/hello' && request.method === 'POST') {
    try {
      return await hello(request, env);
    } catch (error) {
      // Never 500 at the app. This endpoint is a courtesy report from a phone
      // that is not waiting for an answer, and an unhandled throw here — a
      // missing table before `npm run schema` has been run, say — turns every
      // launch into a Worker exception for something nobody is reading.
      console.error('hello failed:', error?.message ?? error);
      return json({ ok: true });
    }
  }

  // Sign in, sign out and "am I signed in?" are the only other calls that work
  // without a session, for the obvious reason.
  if (path === '/api/login' && request.method === 'POST') {
    const body = await request.json().catch(() => ({}));
    if (!constantTimeEquals(body.password ?? '', env.ADMIN_PASSWORD)) {
      // Deliberately slow. A password endpoint that answers instantly invites a
      // script to work through a list against it.
      await new Promise((resolve) => setTimeout(resolve, 700));
      return json({ error: 'كلمة المرور غير صحيحة' }, 401);
    }
    const session = await issueSession(env.SESSION_SECRET, DAYS);
    return new Response(JSON.stringify({ ok: true }), {
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'set-cookie':
          `${COOKIE}=${session}; HttpOnly; Secure; SameSite=Strict; Path=/; ` +
          `Max-Age=${DAYS * 24 * 60 * 60}`,
      },
    });
  }

  if (path === '/api/logout') {
    return new Response(JSON.stringify({ ok: true }), {
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'set-cookie': `${COOKIE}=; HttpOnly; Secure; SameSite=Strict; Path=/; Max-Age=0`,
      },
    });
  }

  const signedIn = await sessionIsValid(
    env.SESSION_SECRET,
    cookieValue(request, COOKIE),
  );
  if (path === '/api/session') return json({ signedIn }, signedIn ? 200 : 401);
  if (!signedIn) return json({ error: 'unauthorised' }, 401);

  try {
    return await handleApi(request, env, path);
  } catch (error) {
    // Safe to surface: these are about configuration and SQL, never about the
    // key material itself.
    return json({ error: String(error?.message ?? error) }, 500);
  }
}

async function hello(request, env) {
  {
    const body = await request.json().catch(() => ({}));
    if (!isUuid(body.licenceId)) return json({ ok: true });

    const at = new Date().toISOString();
    const licenceId = String(body.licenceId).toLowerCase();
    const deviceId = String(body.deviceId ?? '').trim();

    // The handset is the identity, not the subscription number.
    //
    // Uninstalling wipes the ledger, so the next launch mints a new
    // subscription number and would otherwise appear as a second customer.
    // ANDROID_ID survives a reinstall, so a row already belonging to this
    // handset is carried onto the new number instead — first seen, entry count
    // and Drive address all kept.
    //
    // Never touches a row whose subscription has been issued a key. That row is
    // a record of a sale, /api/hello is unauthenticated, and no amount of
    // tidiness is worth letting an unauthenticated request rewrite bookkeeping.
    if (deviceId) {
      await env.DB.prepare(
        `DELETE FROM installs
          WHERE licence_id = ?1
            AND EXISTS (SELECT 1 FROM installs d
                         WHERE d.device_id = ?2 AND d.licence_id <> ?1)
            AND NOT EXISTS (SELECT 1 FROM subscriptions s
                             WHERE s.licence_id = ?1)`,
      )
        .bind(licenceId, deviceId)
        .run();

      await env.DB.prepare(
        `UPDATE installs SET licence_id = ?1
          WHERE device_id = ?2
            AND licence_id <> ?1
            AND NOT EXISTS (SELECT 1 FROM installs e WHERE e.licence_id = ?1)
            AND NOT EXISTS (SELECT 1 FROM subscriptions s
                             WHERE s.licence_id = installs.licence_id)`,
      )
        .bind(licenceId, deviceId)
        .run();
    }

    await env.DB.prepare(
      `INSERT INTO installs
         (licence_id, version, build_mode, platform, device_id, device_name,
          google_email, activated, entries, free_limit, first_seen, last_seen)
       VALUES (?1, ?2, ?7, ?8, ?9, ?10, ?11, ?3, ?4, ?5, ?6, ?6)
       ON CONFLICT(licence_id) DO UPDATE SET
         version = excluded.version,
         build_mode = excluded.build_mode,
         platform = excluded.platform,
         device_id = excluded.device_id,
         device_name = excluded.device_name,
         -- Kept when the phone reports none: signing out of Drive should not
         -- erase who this was.
         google_email = COALESCE(NULLIF(excluded.google_email, ''),
                                 installs.google_email),
         activated = excluded.activated,
         -- Never allowed to fall: the count is a lifetime total, and a lower
         -- number can only mean a stale ping arriving out of order.
         entries = MAX(installs.entries, excluded.entries),
         free_limit = excluded.free_limit,
         last_seen = excluded.last_seen`,
    )
      .bind(
        licenceId,
        String(body.version ?? '').slice(0, 32),
        body.activated ? 1 : 0,
        Number(body.entries) || 0,
        Number(body.freeLimit) || 0,
        at,
        String(body.buildMode ?? '').slice(0, 16),
        String(body.platform ?? '').slice(0, 64),
        deviceId.slice(0, 64),
        String(body.deviceName ?? '').slice(0, 64),
        String(body.googleEmail ?? '').trim().slice(0, 128),
      )
      .run();

    // A restore brought an older subscription number back, and the number the
    // fresh install had been using is now a row nothing will ever update
    // again. Dropped rather than left to look like a second customer.
    //
    // Only ever removes the row the reporting phone is disowning, and only when
    // that row was never given a key: a subscription you have issued for is a
    // record worth more than the tidiness, and deleting it on the word of an
    // unauthenticated request would be a way to erase your own bookkeeping.
    const replaces = String(body.replacesLicenceId ?? '').toLowerCase();
    if (isUuid(replaces) && replaces !== String(body.licenceId).toLowerCase()) {
      await env.DB.prepare(
        `DELETE FROM installs
          WHERE licence_id = ?1
            AND NOT EXISTS (SELECT 1 FROM subscriptions s WHERE s.licence_id = ?1)`,
      )
        .bind(replaces)
        .run();
    }

    return json({ ok: true });
  }
}

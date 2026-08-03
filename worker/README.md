# Licence panel — Cloudflare Worker

Issues activation keys for دفتر الحسابات, keeps the record on the server, and
carries the build notes at **الدليل** inside the panel itself.

The signing key is uploaded **once** as a Worker secret and never again. It is
never sent to the browser and cannot be read back out of Cloudflare — which also
means `C:\keys\daftar_licence_private.key` remains your only recoverable copy.
Losing it means no customer can ever be activated again.

## Shape

| | |
|---|---|
| `src/` | The Worker: routing, session, and the JSON API |
| `src/crypto.js` | Ed25519 signing and the signed session cookie |
| `panel/` | The React app, built by Vite into `panel/dist` |
| `panel/src/docs.js` | The build notes, as data — edit here, redeploy |
| `schema.sql` | D1 tables |

The front end talks to the Worker only through `/api/*`. Nothing about signing,
storage or auth depends on how the panel is written, which is what made
replacing the first hand-written page with React a change to one folder.

## First-time setup

```bash
cd worker
npm install
npm run install:panel
npx wrangler login
```

**1. Create the database** and paste the printed `database_id` into
`wrangler.toml`:

```bash
npx wrangler d1 create daftar-panel
```

**2. Create the tables:**

```bash
npm run schema
```

If you had already applied the first version of `schema.sql` — the one with a
single flat `licences` table — carry those rows across afterwards:

```bash
npm run migrate
```

**3. Set the three secrets.** Each prompts for a value that Cloudflare stores
encrypted and that survives every later deploy:

```bash
npx wrangler secret put LICENCE_PRIVATE_KEY   # the base64 line from C:\keys\daftar_licence_private.key
npx wrangler secret put ADMIN_PASSWORD        # what you type to log in
npx wrangler secret put SESSION_SECRET        # any long random string, never typed again
```

**4. Deploy** — this builds the panel first:

```bash
npm run deploy
```

**5. Open the URL, log in, and read لوحة المعلومات.** It runs the server
self-test on arrival: it signs a string, verifies it, and shows the public key
your stored secret actually produces. That value must equal `Licence.publicKey`
in `lib/core/licence.dart`. It is the check that catches a wrong key upload
before a customer does.

## What it manages

- **لوحة المعلومات** — counts, subscriptions per month, latest release, server health.
- **الاشتراكات** — issue, re-issue, verify, attach to a customer, revoke, delete.
- **العملاء** — one customer, many subscriptions.
- **الإصدارات** — every APK you shipped: version, code, date, free limit, obfuscation, symbols path, what changed.
- **النشاط** — append-only log of everything done here.
- **الدليل** — the build and release notes, searchable.

## What it does not do

**Revoking does not disable anyone's copy.** The app verifies a signature
offline and never contacts this server — that is what makes it work in Syria
with no connection. «إيقاف» records your decision; it does not enforce it. Real
revocation would need the app to check in, and an app that must check in is an
app that stops working on a bad day.

## Local development

```bash
npm run schema:local
npx wrangler dev            # serves the built panel and the API together
```

`wrangler dev` reads secrets from `.dev.vars`, which is gitignored:

```
LICENCE_PRIVATE_KEY=...
ADMIN_PASSWORD=...
SESSION_SECRET=...
```

For fast UI work, run Vite separately — it proxies `/api` to the local Worker:

```bash
npm --prefix panel run dev
```

## Interchangeable with the local tools

The Worker, `tools/licence/bin/issue.dart` and `tools/licence/issue.html` all
sign the same way with the same key, and Ed25519 is deterministic — the same
subscription number produces a byte-identical key in all three. Verified against
each other, not assumed. Use whichever is to hand; the offline ones still work
when this Worker is unreachable.

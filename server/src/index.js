import { createRemoteJWKSet, jwtVerify } from 'jose';
import { deletePage, homePage, privacyPage } from './pages.js';

const SESSION_MS = 180 * 24 * 60 * 60 * 1000;
const RENEW_WHEN_LEFT_MS = SESSION_MS - 24 * 60 * 60 * 1000;
const KEEP_BACKUPS = 7;
// D1 refuses rows over 2 MB; this leaves room for the other columns.
const MAX_BODY = 1_800_000;

class HttpError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

const json = (body, status = 200) =>
  Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });

async function sha256(text) {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function newToken() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function readJson(request) {
  if (Number(request.headers.get('Content-Length') ?? 0) > MAX_BODY) {
    throw new HttpError(413, 'too_large');
  }
  const text = await request.text();
  if (text.length > MAX_BODY) throw new HttpError(413, 'too_large');
  try {
    const body = JSON.parse(text);
    if (body && typeof body === 'object') return body;
  } catch {
    // Falls through to the same answer as a non-object.
  }
  throw new HttpError(400, 'bad_request');
}

const META = 'rev, content_id AS id, tx_count AS count, created_at AS createdAt';

const latestMeta = (env, userId) =>
  env.DB.prepare(`SELECT ${META} FROM backups WHERE user_id = ? ORDER BY rev DESC LIMIT 1`)
    .bind(userId)
    .first();

/** The user is only ever taken from the session, never from the request. */
async function requireUser(request, env) {
  const token = /^Bearer ([0-9a-f]{64})$/.exec(request.headers.get('Authorization') ?? '')?.[1];
  if (!token) throw new HttpError(401, 'signed_out');
  const hash = await sha256(token);
  const now = Date.now();
  const session = await env.DB.prepare(
    'SELECT user_id, expires_at FROM sessions WHERE token_hash = ? AND expires_at > ?',
  )
    .bind(hash, now)
    .first();
  if (!session) throw new HttpError(401, 'signed_out');
  if (session.expires_at - now < RENEW_WHEN_LEFT_MS) {
    await env.DB.prepare('UPDATE sessions SET expires_at = ? WHERE token_hash = ?')
      .bind(now + SESSION_MS, hash)
      .run();
  }
  return { userId: session.user_id, hash };
}

const deleteUser = (env, userId) =>
  env.DB.batch(
    [
      'DELETE FROM backups WHERE user_id = ?',
      'DELETE FROM sessions WHERE user_id = ?',
      'DELETE FROM users WHERE id = ?',
    ].map((sql) => env.DB.prepare(sql).bind(userId)),
  );

async function saveBackup(request, env, userId) {
  const { id, base, device, day, count, data } = await readJson(request);
  const valid =
    /^[0-9a-f]{64}$/.test(id) &&
    Number.isSafeInteger(base) &&
    base >= 0 &&
    /^[0-9a-f-]{36}$/.test(device) &&
    /^\d{4}-\d\d-\d\d$/.test(day) &&
    Number.isSafeInteger(count) &&
    count >= 0 &&
    typeof data === 'string' &&
    /^[A-Za-z0-9+/]+=*$/.test(data);
  if (!valid) throw new HttpError(400, 'bad_request');

  // Inserts only if nobody else has backed up since `base`, in one statement
  // so that two phones can't both win.
  const { meta } = await env.DB.prepare(
    `INSERT INTO backups (user_id, rev, content_id, device, day, tx_count, created_at, data)
     SELECT ?1, ?2 + 1, ?3, ?4, ?5, ?6, ?7, ?8
     WHERE (SELECT COALESCE(MAX(rev), 0) FROM backups WHERE user_id = ?1) = ?2`,
  )
    .bind(userId, base, id, device, day, count, Date.now(), data)
    .run();
  const latest = await latestMeta(env, userId);
  if (meta.changes === 0) {
    // A repeat of an upload whose answer got lost is a success.
    return latest?.id === id ? json(latest) : json({ error: 'conflict', latest }, 409);
  }

  await env.DB.prepare(
    `DELETE FROM backups WHERE user_id = ?1 AND rev NOT IN (
       SELECT MAX(rev) FROM backups WHERE user_id = ?1
       GROUP BY day, device ORDER BY MAX(rev) DESC LIMIT ${KEEP_BACKUPS})`,
  )
    .bind(userId)
    .run();
  return json(latest);
}

/** `keys` resolves Google's signing keys; tests pass their own. */
export function createApp(keys) {
  async function googleUser(request, env) {
    const { idToken } = await readJson(request);
    if (typeof idToken !== 'string') throw new HttpError(400, 'bad_request');
    try {
      const { payload } = await jwtVerify(idToken, keys, {
        issuer: ['https://accounts.google.com', 'accounts.google.com'],
        audience: env.GOOGLE_CLIENT_ID,
        algorithms: ['RS256'],
        requiredClaims: ['sub', 'exp'],
      });
      return payload.sub;
    } catch (error) {
      // Not being able to reach Google is our problem, not a bad token.
      if (!error?.code?.startsWith('ERR_J') || error.code === 'ERR_JWKS_TIMEOUT') throw error;
      throw new HttpError(401, 'bad_google_token');
    }
  }

  async function signIn(request, env) {
    const userId = await googleUser(request, env);
    const token = newToken();
    const now = Date.now();
    await env.DB.batch([
      env.DB.prepare('DELETE FROM sessions WHERE expires_at <= ?').bind(now),
      env.DB.prepare('INSERT INTO users (id, created_at) VALUES (?, ?) ON CONFLICT DO NOTHING').bind(userId, now),
      env.DB.prepare('INSERT INTO sessions (token_hash, user_id, expires_at) VALUES (?, ?, ?)').bind(
        await sha256(token),
        userId,
        now + SESSION_MS,
      ),
    ]);
    return json({ token, latest: await latestMeta(env, userId) });
  }

  async function route(request, env) {
    const { pathname } = new URL(request.url);
    const key = `${request.method} ${pathname}`;
    if (key === 'GET /') return homePage();
    if (key === 'GET /privacy') return privacyPage();
    if (key === 'GET /delete-account') return deletePage(env.GOOGLE_CLIENT_ID);

    const ip = request.headers.get('CF-Connecting-IP') ?? 'unknown';
    if (!(await env.LIMITER.limit({ key: ip })).success) throw new HttpError(429, 'slow_down');

    if (key === 'POST /v1/session') return signIn(request, env);
    if (key === 'POST /v1/delete-account') {
      await deleteUser(env, await googleUser(request, env));
      return json({ ok: true });
    }

    if (!pathname.startsWith('/v1/')) throw new HttpError(404, 'not_found');
    const { userId, hash } = await requireUser(request, env);
    if (key === 'DELETE /v1/session') {
      await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(hash).run();
      return json({ ok: true });
    }
    if (key === 'DELETE /v1/account') {
      await deleteUser(env, userId);
      return json({ ok: true });
    }
    if (key === 'POST /v1/backups') return saveBackup(request, env, userId);
    if (key === 'GET /v1/backups') {
      const { results } = await env.DB.prepare(
        `SELECT ${META} FROM backups WHERE user_id = ? ORDER BY rev DESC`,
      )
        .bind(userId)
        .all();
      return json({ backups: results });
    }
    const rev = /^GET \/v1\/backups\/(\d{1,15})$/.exec(key)?.[1];
    if (rev) {
      const row = await env.DB.prepare(`SELECT ${META}, data FROM backups WHERE user_id = ? AND rev = ?`)
        .bind(userId, Number(rev))
        .first();
      if (row) return json(row);
    }
    throw new HttpError(404, 'not_found');
  }

  return {
    async fetch(request, env) {
      try {
        return await route(request, env);
      } catch (error) {
        if (error instanceof HttpError) return json({ error: error.code }, error.status);
        // The message only: never the request, which holds tokens and money.
        console.error('request failed:', error?.message);
        return json({ error: 'server_error' }, 500);
      }
    },
  };
}

export default createApp(
  createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs')),
);

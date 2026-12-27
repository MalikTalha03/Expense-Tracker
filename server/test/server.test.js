import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, test } from 'node:test';
import { SignJWT, generateKeyPair } from 'jose';
import { getPlatformProxy } from 'wrangler';
import { createApp } from '../src/index.js';

let proxy, env, app, google, allowed;
const CLIENT = 'test-client';
const DEVICE = '00000000-0000-4000-8000-000000000001';

before(async () => {
  google = await generateKeyPair('RS256');
  app = createApp(google.publicKey);
  proxy = await getPlatformProxy({ persist: false });
  const { DB } = proxy.env;
  env = { DB, GOOGLE_CLIENT_ID: CLIENT, LIMITER: { limit: async () => ({ success: allowed }) } };
  const sql = readFileSync(new URL('../migrations/0001_initial.sql', import.meta.url), 'utf8');
  for (const s of sql.replace(/--.*$/gm, '').split(';')) if (s.trim()) await DB.prepare(s).run();
});
after(() => proxy.dispose());
beforeEach(async () => {
  allowed = true;
  for (const t of ['backups', 'sessions', 'users']) await env.DB.prepare(`DELETE FROM ${t}`).run();
});

const idToken = (sub, { aud = CLIENT, iss = 'https://accounts.google.com', exp = '1h', key = google.privateKey } = {}) =>
  new SignJWT({}).setProtectedHeader({ alg: 'RS256' }).setSubject(sub).setAudience(aud).setIssuer(iss)
    .setIssuedAt().setExpirationTime(exp).sign(key);

async function call(method, path, { token, body } = {}) {
  const r = await app.fetch(new Request(`https://x${path}`, {
    method,
    headers: token ? { Authorization: `Bearer ${token}` } : {},
    body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  return { status: r.status, body: await r.json() };
}
const signIn = async (sub) => (await call('POST', '/v1/session', { body: { idToken: await idToken(sub) } })).body;
const backup = (n, base, over = {}) =>
  ({ id: String(n).padStart(64, '0'), base, device: DEVICE, day: '2026-12-27', count: n, data: 'QUJD', ...over });

test('B1, C1: first sign-in creates an account, a later one finds the backup', async () => {
  const first = await signIn('a');
  assert.equal(first.latest, null);
  assert.equal((await call('POST', '/v1/backups', { token: first.token, body: backup(3, 0) })).status, 200);
  const second = await signIn('a');
  assert.equal(second.latest.count, 3);
  assert.equal((await call('GET', '/v1/backups/1', { token: second.token })).body.data, 'QUJD');
});

test('B7: forged, expired, wrong-app and wrong-issuer tokens are refused', async () => {
  const other = await generateKeyPair('RS256');
  for (const bad of [
    await idToken('a', { key: other.privateKey }),
    await idToken('a', { exp: '-1h' }),
    await idToken('a', { aud: 'other-app' }),
    await idToken('a', { iss: 'https://evil.example' }),
    'nonsense',
  ]) assert.equal((await call('POST', '/v1/session', { body: { idToken: bad } })).status, 401);
  assert.equal((await env.DB.prepare('SELECT COUNT(*) n FROM users').first()).n, 0);
});

test('D7: a stale phone cannot overwrite a newer backup', async () => {
  const { token } = await signIn('a');
  await call('POST', '/v1/backups', { token, body: backup(1, 0) });
  const stale = await call('POST', '/v1/backups', { token, body: backup(2, 0) });
  assert.equal(stale.status, 409);
  assert.equal(stale.body.latest.rev, 1);
  const racing = await Promise.all([3, 4, 5].map((n) => call('POST', '/v1/backups', { token, body: backup(n, 1) })));
  assert.deepEqual(racing.map((r) => r.status).sort(), [200, 409, 409]);
});

test('D8: repeating an upload whose answer was lost is harmless', async () => {
  const { token } = await signIn('a');
  await call('POST', '/v1/backups', { token, body: backup(1, 0) });
  const again = await call('POST', '/v1/backups', { token, body: backup(1, 0) });
  assert.equal(again.status, 200);
  assert.equal(again.body.rev, 1);
  assert.equal((await call('GET', '/v1/backups', { token })).body.backups.length, 1);
});

test('keeps the newest backup of each of the last 7 days', async () => {
  const { token } = await signIn('a');
  let base = 0;
  for (let d = 10; d < 20; d++) {
    for (let i = 0; i < 2; i++) {
      const r = await call('POST', '/v1/backups', { token, body: backup(base + 1, base, { day: `2026-12-${d}` }) });
      assert.equal(r.status, 200);
      base = r.body.rev;
    }
  }
  const { backups } = (await call('GET', '/v1/backups', { token })).body;
  assert.deepEqual(backups.map((b) => b.rev), [20, 18, 16, 14, 12, 10, 8]);
});

test('F1: users only ever reach their own backups', async () => {
  const a = await signIn('a');
  const b = await signIn('b');
  await call('POST', '/v1/backups', { token: a.token, body: backup(1, 0) });
  assert.equal((await call('GET', '/v1/backups/1', { token: b.token })).status, 404);
  assert.deepEqual((await call('GET', '/v1/backups', { token: b.token })).body.backups, []);
  await call('DELETE', '/v1/account', { token: b.token });
  assert.equal((await call('GET', '/v1/backups/1', { token: a.token })).status, 200);
});

test('E1, E4, F2: sessions end, expire and are stored hashed', async () => {
  const { token } = await signIn('a');
  const row = await env.DB.prepare('SELECT token_hash FROM sessions').first();
  assert.notEqual(row.token_hash, token);
  await call('DELETE', '/v1/session', { token });
  assert.equal((await call('GET', '/v1/backups', { token })).status, 401);
  const second = await signIn('a');
  await env.DB.prepare('UPDATE sessions SET expires_at = 1').run();
  assert.equal((await call('GET', '/v1/backups', { token: second.token })).status, 401);
  assert.equal((await call('GET', '/v1/backups')).status, 401);
});

test('E6, E8: deleting an account removes everything, from the app or the web', async () => {
  for (const viaWeb of [false, true]) {
    const { token } = await signIn('a');
    await call('POST', '/v1/backups', { token, body: backup(1, 0) });
    const r = viaWeb
      ? await call('POST', '/v1/delete-account', { body: { idToken: await idToken('a') } })
      : await call('DELETE', '/v1/account', { token });
    assert.equal(r.status, 200);
    for (const t of ['users', 'sessions', 'backups']) {
      assert.equal((await env.DB.prepare(`SELECT COUNT(*) n FROM ${t}`).first()).n, 0, t);
    }
  }
});

test('D10, F4: rejects huge, malformed and too frequent requests', async () => {
  const { token } = await signIn('a');
  const big = 'A'.repeat(1_700_000);
  assert.equal((await call('POST', '/v1/backups', { token, body: backup(1, 0, { data: big }) })).status, 200);
  assert.equal((await call('POST', '/v1/backups', { token, body: backup(2, 1, { data: big + big }) })).status, 413);
  for (const over of [{ id: 'x' }, { base: -1 }, { day: 'today' }, { data: '' }, { data: '<b>' }, { count: 1.5 }]) {
    assert.equal((await call('POST', '/v1/backups', { token, body: backup(2, 1, over) })).status, 400);
  }
  allowed = false;
  assert.equal((await call('GET', '/v1/backups', { token })).status, 429);
});

test('public pages load', async () => {
  for (const path of ['/', '/privacy', '/delete-account']) {
    const r = await app.fetch(new Request(`https://x${path}`), env);
    assert.equal(r.status, 200);
    assert.match(await r.text(), /ExpenseMate/);
  }
});

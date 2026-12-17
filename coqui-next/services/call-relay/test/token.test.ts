import assert from 'node:assert/strict';
import { test } from 'node:test';
import { REFUSED_FIELDS } from '../src/wire.ts';
import {
  ANDROID_ORIGIN,
  APP_IDS,
  GOOD_BODY,
  IOS_ORIGIN,
  START_MS,
  WEB_ORIGIN,
  addTester,
  callToken,
  makeRig,
  seedUsers,
} from './fakes.ts';

async function code(response: Response): Promise<string> {
  const body = (await response.json()) as { error: { code: string } };
  return body.error.code;
}

function rig() {
  const r = makeRig();
  seedUsers(r, 'alice', 'bob');
  return r;
}

void test('origin: missing, unlisted and mismatched origins are 403', async () => {
  const r = rig();
  for (const origin of [null, '', 'https://evil.example.test', 'https://app.example.test/']) {
    const response = await callToken(r, { origin });
    assert.equal(response.status, 403);
    assert.equal(await code(response), 'origin_not_allowed');
  }
  const mismatch = await callToken(r, { origin: IOS_ORIGIN, appCheck: r.appCheck.mint(APP_IDS.web) });
  assert.equal(mismatch.status, 403);
  assert.equal(await code(mismatch), 'origin_not_allowed');
  const android = await callToken(r, { origin: ANDROID_ORIGIN, appCheck: r.appCheck.mint(APP_IDS.android) });
  assert.equal(android.status, 200);
});

void test('auth: no bearer is 401 auth_required', async () => {
  const response = await callToken(rig(), { bearer: null });
  assert.equal(response.status, 401);
  assert.equal(await code(response), 'auth_required');
});

void test('auth: bad and revoked ID tokens are 401 auth_invalid', async () => {
  const r = rig();
  r.idTokens.revoked.add('idtoken-bob');
  for (const bearer of ['idtoken-nobody', 'idtoken-bob']) {
    const response = await callToken(r, { bearer });
    assert.equal(response.status, 401);
    assert.equal(await code(response), 'auth_invalid');
  }
});

void test('auth: tester codes work when valid and fail when unknown, inactive, expired or mismatched', async () => {
  const r = rig();
  const good = `coqui_t_ABCDEFGH_${'a'.repeat(24)}`;
  await addTester(r, good, { id: 'ABCDEFGH', active: true, expiresAtMs: START_MS + 1000 });
  const inactive = `coqui_t_INACTIVE_${'b'.repeat(24)}`;
  await addTester(r, inactive, { id: 'INACTIVE', active: false, expiresAtMs: START_MS + 1000 });
  const expired = `coqui_t_EXPIRED1_${'c'.repeat(24)}`;
  await addTester(r, expired, { id: 'EXPIRED1', active: true, expiresAtMs: START_MS });
  const wrongId = `coqui_t_WRONGID1_${'d'.repeat(24)}`;
  await addTester(r, wrongId, { id: 'OTHERID1', active: true, expiresAtMs: START_MS + 1000 });
  assert.equal((await callToken(r, { bearer: good })).status, 200);
  for (const bearer of [inactive, expired, wrongId, `coqui_t_UNKNOWN1_${'e'.repeat(24)}`]) {
    const response = await callToken(r, { bearer });
    assert.equal(response.status, 401);
    assert.equal(await code(response), 'auth_invalid');
  }
});

void test('auth: tester codes are refused while disabled', async () => {
  const r = makeRig({ allowTesterCodes: false });
  const good = `coqui_t_ABCDEFGH_${'a'.repeat(24)}`;
  await addTester(r, good, { id: 'ABCDEFGH', active: true, expiresAtMs: START_MS + 1000 });
  const response = await callToken(r, { bearer: good });
  assert.equal(response.status, 401);
  assert.equal(await code(response), 'auth_invalid');
});

void test('app check: missing, invalid, reused and unlisted app ids are 401', async () => {
  const r = rig();
  const reused = r.appCheck.mint(APP_IDS.web);
  assert.equal((await callToken(r, { appCheck: reused })).status, 200);
  r.appCheck.tokens.set('stranger', 'app-unlisted');
  for (const appCheck of [null, '', 'garbage', reused, 'stranger']) {
    const response = await callToken(r, { bearer: 'idtoken-bob', appCheck });
    assert.equal(response.status, 401);
    assert.equal(await code(response), 'app_check_failed');
  }
});

void test('body: every refused field is 400, even null', async () => {
  for (const field of REFUSED_FIELDS) {
    for (const value of ['x', null]) {
      const r = rig();
      const response = await callToken(r, { bearer: 'idtoken-bob', body: { ...GOOD_BODY, [field]: value } });
      assert.equal(response.status, 400, field);
      assert.equal(await code(response), 'invalid_request');
    }
  }
});

void test('body: unknown call, bad json, non-object and oversized bodies are 400', async () => {
  const r = rig();
  const bodies: Array<{ body?: unknown; rawBody?: string }> = [
    { body: { language: 'es', placeId: 'casa', callId: 'nope' } },
    { body: { language: 'fr', placeId: 'casa', callId: 'casa_main' } },
    { body: { placeId: 'casa', callId: 'casa_main' } },
    { rawBody: '{not json' },
    { rawBody: '[1,2]' },
    { body: { ...GOOD_BODY, wordsOpen: 'hola' } },
    { body: { ...GOOD_BODY, wordsHeard: { a: 1 } } },
    { body: { ...GOOD_BODY, filler: 'x'.repeat(20_000) } },
  ];
  for (const item of bodies) {
    const response = await callToken(r, { bearer: 'idtoken-bob', ...item });
    assert.equal(response.status, 400);
    assert.equal(await code(response), 'invalid_request');
  }
});

void test('body: other unknown keys are ignored', async () => {
  const r = rig();
  const response = await callToken(r, { body: { ...GOOD_BODY, extra: 'ok' } });
  assert.equal(response.status, 200);
});

void test('200: shape, headers, own host and expiry', async () => {
  const r = rig();
  const response = await callToken(r);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Cache-Control'), 'no-store');
  assert.equal(response.headers.get('Content-Type'), 'application/json');
  assert.equal(response.headers.get('Access-Control-Allow-Origin'), WEB_ORIGIN);
  assert.match(response.headers.get('Vary') ?? '', /Origin/);
  const body = (await response.json()) as Record<string, unknown>;
  assert.deepEqual(Object.keys(body).sort(), [
    'conversationToken',
    'connectionType',
    'dailyLimit',
    'expiresAt',
    'maxDurationSeconds',
    'remainingToday',
    'signedUrl',
  ].sort());
  const url = new URL(String(body['signedUrl']));
  assert.equal(url.protocol, 'wss:');
  assert.equal(url.host, 'calls.example.test');
  assert.equal(url.pathname, '/v1/call/ws');
  assert.match(url.searchParams.get('ticket') ?? '', /^[A-Za-z0-9_-]{43}$/);
  assert.ok(!String(body['signedUrl']).includes('elevenlabs'));
  assert.equal(body['conversationToken'], null);
  assert.equal(body['connectionType'], 'websocket');
  assert.equal(body['expiresAt'], new Date(START_MS + 60_000).toISOString());
  assert.equal(body['maxDurationSeconds'], 420);
  assert.equal(body['dailyLimit'], 3);
  assert.equal(body['remainingToday'], 2);
});

void test('200: maxDurationSeconds is min(420, (minutes + 2) * 60)', async () => {
  const r = rig();
  const short = await callToken(r, { body: GOOD_BODY });
  assert.equal(((await short.json()) as { maxDurationSeconds: number }).maxDurationSeconds, 420);
  const r2 = rig();
  const sub = await callToken(r2, { bearer: 'idtoken-alice', body: { ...GOOD_BODY, callId: 'casa_short' } });
  assert.equal(((await sub.json()) as { maxDurationSeconds: number }).maxDurationSeconds, 300);
  const r3 = rig();
  const long = await callToken(r3, { bearer: 'idtoken-bob', body: { ...GOOD_BODY, callId: 'casa_long' } });
  assert.equal(((await long.json()) as { maxDurationSeconds: number }).maxDurationSeconds, 420);
});

void test('upstream: provider throws and offline store are 503 upstream_unavailable', async () => {
  const r = rig();
  r.idTokens.throwing = true;
  assert.equal(await code(await callToken(r)), 'upstream_unavailable');
  r.idTokens.throwing = false;
  r.appCheck.throwing = true;
  assert.equal(await code(await callToken(r)), 'upstream_unavailable');
  r.appCheck.throwing = false;
  r.store.offline = true;
  const response = await callToken(r);
  assert.equal(response.status, 503);
  assert.equal(await code(response), 'upstream_unavailable');
  const tester = rig();
  const t = `coqui_t_ABCDEFGH_${'a'.repeat(24)}`;
  tester.testers.throwing = true;
  assert.equal((await callToken(tester, { bearer: t })).status, 503);
});

void test('routing and preflight', async () => {
  const r = rig();
  const preflight = await callToken(r, { method: 'OPTIONS', bearer: null, appCheck: null });
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('Access-Control-Allow-Origin'), WEB_ORIGIN);
  assert.equal(preflight.headers.get('Access-Control-Allow-Methods'), 'POST');
  assert.equal(preflight.headers.get('Access-Control-Allow-Headers'), 'Authorization, Content-Type, X-Firebase-AppCheck');
  assert.equal(preflight.headers.get('Access-Control-Max-Age'), '600');
  assert.match(preflight.headers.get('Vary') ?? '', /Origin/);
  const refused = await callToken(r, { method: 'OPTIONS', origin: 'https://evil.example.test' });
  assert.equal(refused.status, 403);
  assert.equal(refused.headers.get('Access-Control-Allow-Origin'), null);
  assert.equal((await callToken(r, { method: 'GET' })).status, 405);
  assert.equal((await r.relay.handleHttp(new Request('https://calls.example.test/other'))).status, 404);
  const upgrade = await r.relay.handleHttp(new Request('https://calls.example.test/v1/call/ws'));
  assert.equal(upgrade.status, 426);
});

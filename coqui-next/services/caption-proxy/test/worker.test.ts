import assert from 'node:assert/strict';
import { test } from 'node:test';
import { handleCaptionRequest } from '../src/worker/worker.ts';
import type { CaptionWorkerEnv } from '../src/worker/worker.ts';
import { ES_BASE_URL, VIDEO_ID, expectedVtt, playerJson, stageOnlyJson3 } from './fixtures/fixtures.ts';
import { jsonResponse, makeDeps } from './helpers.ts';
import type { FakeUpstreamOptions } from './helpers.ts';

const BASE = 'https://proxy.example/';

function req(query: string, init?: RequestInit): Request {
  return new Request(`${BASE}?${query}`, init);
}

function acHeaders(res: Response): string[] {
  return [...res.headers.keys()].filter((k) => k.toLowerCase().startsWith('access-control-'));
}

async function run(
  request: Request,
  env: CaptionWorkerEnv = {},
  opts: FakeUpstreamOptions = {},
) {
  const h = makeDeps(opts);
  const res = await handleCaptionRequest(request, env, h.deps, h.waitUntil);
  await Promise.all(h.pending);
  return { res, ...h };
}

void test('native request returns VTT without CORS headers', async () => {
  const { res } = await run(req(`v=${VIDEO_ID}&lang=es`));
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('Content-Type'), 'text/vtt; charset=utf-8');
  assert.equal(res.headers.get('Cache-Control'), 'public, max-age=86400');
  assert.equal(res.headers.get('Access-Control-Allow-Origin'), null);
  assert.equal(await res.text(), expectedVtt);
});

void test('allowed https origin gets exact ACAO', async () => {
  const env = { ALLOWED_ORIGINS: 'https://app.example.com' };
  const { res } = await run(
    req(`v=${VIDEO_ID}`, { headers: { Origin: 'https://app.example.com' } }),
    env,
  );
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('Access-Control-Allow-Origin'), 'https://app.example.com');
});

void test('loopback and capacitor origins are blocked even when listed', async () => {
  for (const origin of ['http://localhost:5173', 'capacitor://localhost']) {
    const { res, calls } = await run(req(`v=${VIDEO_ID}`, { headers: { Origin: origin } }), {
      ALLOWED_ORIGINS: origin,
    });
    assert.equal(res.status, 403);
    assert.equal(await res.text(), 'Origin not allowed');
    assert.deepEqual(acHeaders(res), []);
    assert.equal(calls.length, 0);
  }
});

void test('no allowlist plus any Origin is 403', async () => {
  const { res } = await run(req(`v=${VIDEO_ID}`, { headers: { Origin: 'https://example.com' } }));
  assert.equal(res.status, 403);
});

void test('OPTIONS from allowed origin is 204 with CORS', async () => {
  const { res } = await run(
    req('', { method: 'OPTIONS', headers: { Origin: 'https://example.com' } }),
    { ALLOWED_ORIGINS: 'https://example.com' },
  );
  assert.equal(res.status, 204);
  assert.equal(res.headers.get('Access-Control-Allow-Origin'), 'https://example.com');
  assert.equal(res.headers.get('Access-Control-Allow-Methods'), 'GET, OPTIONS');
});

void test('POST is 405', async () => {
  const { res } = await run(req(`v=${VIDEO_ID}`, { method: 'POST' }));
  assert.equal(res.status, 405);
  assert.equal(await res.text(), 'Method not allowed');
});

void test('invalid video id is 400 with zero upstream calls', async () => {
  for (const q of ['', 'v=short', 'v=has space!!']) {
    const { res, calls } = await run(req(q));
    assert.equal(res.status, 400);
    assert.equal(await res.text(), 'Invalid video id');
    assert.equal(calls.length, 0);
  }
});

void test('invalid lang falls back to es', async () => {
  const { calls, cache } = await run(req(`v=${VIDEO_ID}&lang=not%20valid!!`));
  assert.equal(calls.length, 2);
  assert.ok(cache.store.has(`https://coqui-caption-cache.internal/${VIDEO_ID}/es`));
});

void test('upstream player body and user agent match the legacy worker', async () => {
  const { calls } = await run(req(`v=${VIDEO_ID}`));
  const player = calls[0];
  assert.equal(player?.url, 'https://www.youtube.com/youtubei/v1/player');
  assert.equal(player.init?.method, 'POST');
  assert.deepEqual(player.init.headers, {
    'Content-Type': 'application/json',
    'User-Agent': 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3 like Mac OS X)',
  });
  assert.equal(
    player.init.body,
    JSON.stringify({
      context: { client: { clientName: 'IOS', clientVersion: '20.10.4' } },
      videoId: VIDEO_ID,
    }),
  );
  const caption = calls[1];
  assert.equal(caption?.url, `${ES_BASE_URL}&fmt=json3`);
});

void test('player failures map to 502', async () => {
  const cases: FakeUpstreamOptions[] = [
    { player: () => new Response('no', { status: 500 }) },
    {
      player: () => {
        throw new Error('boom');
      },
    },
    { player: () => new Response('{not json', { status: 200 }) },
  ];
  for (const opts of cases) {
    const { res } = await run(req(`v=${VIDEO_ID}`), {}, opts);
    assert.equal(res.status, 502);
    assert.equal(await res.text(), 'Upstream player lookup failed');
  }
});

void test('no tracks is 404', async () => {
  const { res } = await run(req(`v=${VIDEO_ID}`), {}, { player: () => jsonResponse({}) });
  assert.equal(res.status, 404);
  assert.equal(await res.text(), 'No captions available');
});

void test('baseUrl outside youtube https is 502 and never fetched', async () => {
  for (const bad of ['https://evil.example/api/timedtext', 'http://www.youtube.com/api/timedtext', 'not a url']) {
    const { res, calls } = await run(req(`v=${VIDEO_ID}`), {}, {
      player: () => jsonResponse(playerJson(bad)),
    });
    assert.equal(res.status, 502);
    assert.equal(await res.text(), 'Upstream caption fetch failed');
    assert.equal(calls.length, 1);
  }
});

void test('caption failures map to 502', async () => {
  const cases: FakeUpstreamOptions[] = [
    { caption: () => new Response('no', { status: 503 }) },
    {
      caption: () => {
        throw new Error('boom');
      },
    },
    { caption: () => new Response('{bad', { status: 200 }) },
  ];
  for (const opts of cases) {
    const { res } = await run(req(`v=${VIDEO_ID}`), {}, opts);
    assert.equal(res.status, 502);
    assert.equal(await res.text(), 'Upstream caption fetch failed');
  }
});

void test('stage-only captions are 404', async () => {
  const { res } = await run(req(`v=${VIDEO_ID}`), {}, { caption: () => jsonResponse(stageOnlyJson3) });
  assert.equal(res.status, 404);
  assert.equal(await res.text(), 'No timed captions found');
});

void test('second request is served from cache and cache holds no CORS headers', async () => {
  const h = makeDeps();
  const env = { ALLOWED_ORIGINS: 'https://example.com' };
  const mk = () => req(`v=${VIDEO_ID}`, { headers: { Origin: 'https://example.com' } });
  const first = await handleCaptionRequest(mk(), env, h.deps, h.waitUntil);
  await Promise.all(h.pending);
  assert.equal(first.status, 200);
  assert.equal(h.calls.length, 2);

  const key = `https://coqui-caption-cache.internal/${VIDEO_ID}/es`;
  const entry = h.cache.store.get(key);
  assert.ok(entry);
  assert.deepEqual(acHeaders(entry), []);

  const second = await handleCaptionRequest(mk(), env, h.deps, h.waitUntil);
  assert.equal(h.calls.length, 2);
  assert.equal(second.status, 200);
  assert.equal(second.headers.get('Access-Control-Allow-Origin'), 'https://example.com');
  assert.equal(await second.text(), expectedVtt);
});

void test('cache key lowercases the language like the legacy worker', async () => {
  const { cache } = await run(req(`v=${VIDEO_ID}&lang=es-MX`));
  assert.ok(cache.store.has(`https://coqui-caption-cache.internal/${VIDEO_ID}/es-mx`));
});

void test('normalised loopback origins are blocked with no CORS and no upstream calls', async () => {
  const forms = ['https://localhost.', 'https://[::ffff:7f00:1]'];
  for (const origin of forms) {
    const { res, calls } = await run(req(`v=${VIDEO_ID}`, { headers: { Origin: origin } }), {
      ALLOWED_ORIGINS: [...forms, 'https://foo.localhost.', 'https://[::ffff:127.0.0.1]', 'https://[::]', 'https://2130706433'].join(','),
    });
    assert.equal(res.status, 403);
    assert.deepEqual(acHeaders(res), []);
    assert.equal(calls.length, 0);
  }
});

void test('both upstream fetches use redirect manual', async () => {
  const { calls } = await run(req(`v=${VIDEO_ID}`));
  assert.equal(calls.length, 2);
  assert.equal(calls[0]?.init?.redirect, 'manual');
  assert.equal(calls[1]?.init?.redirect, 'manual');
});

void test('redirects from upstream are 502 and never followed', async () => {
  const redirect = () =>
    new Response(null, { status: 302, headers: { Location: 'https://evil.example/' } });
  const p = await run(req(`v=${VIDEO_ID}`), {}, { player: redirect });
  assert.equal(p.res.status, 502);
  assert.equal(await p.res.text(), 'Upstream player lookup failed');
  assert.ok(!p.calls.some((c) => c.url.includes('evil.example')));
  const c = await run(req(`v=${VIDEO_ID}`), {}, { caption: redirect });
  assert.equal(c.res.status, 502);
  assert.equal(await c.res.text(), 'Upstream caption fetch failed');
  assert.ok(!c.calls.some((x) => x.url.includes('evil.example')));
});

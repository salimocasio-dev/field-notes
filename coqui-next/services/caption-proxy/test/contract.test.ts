import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createNativeCaptionClient } from '../src/native/caption-client.ts';
import type { NativeHttpGet } from '../src/native/native-http.ts';
import { handleCaptionRequest } from '../src/worker/worker.ts';
import type { CaptionWorkerEnv } from '../src/worker/worker.ts';
import { VIDEO_ID, expectedVtt, stageOnlyJson3 } from './fixtures/fixtures.ts';
import { jsonResponse, makeDeps } from './helpers.ts';
import type { FakeUpstreamOptions } from './helpers.ts';

const PROXY = 'https://proxy.example/captions';

function wire(env: CaptionWorkerEnv, opts: FakeUpstreamOptions = {}) {
  const h = makeDeps(opts);
  const seenHeaders: string[][] = [];
  const http: NativeHttpGet = async (r) => {
    seenHeaders.push(Object.keys(r.headers));
    const request = new Request(r.url, { method: 'GET', headers: { ...r.headers } });
    const res = await handleCaptionRequest(request, env, h.deps, h.waitUntil);
    await Promise.all(h.pending);
    const headers: Record<string, string> = {};
    res.headers.forEach((v, k) => {
      headers[k] = v;
    });
    return { status: res.status, headers, data: await res.text() };
  };
  return {
    client: createNativeCaptionClient({ proxyUrl: PROXY, http }),
    h,
    seenHeaders,
  };
}

void test('native round trip works with ALLOWED_ORIGINS unset and set', async () => {
  for (const env of [{}, { ALLOWED_ORIGINS: 'https://app.example.com' }]) {
    const { client, seenHeaders } = wire(env);
    assert.deepEqual(await client.fetchCaptions(VIDEO_ID, 'es'), { kind: 'ok', vtt: expectedVtt });
    assert.deepEqual(seenHeaders[0], ['Accept']);
  }
});

void test('invalid lang falls back identically on both sides', async () => {
  const { client, h } = wire({});
  const result = await client.fetchCaptions(VIDEO_ID, 'bad lang!');
  assert.equal(result.kind, 'ok');
  assert.ok(h.cache.store.has(`https://coqui-caption-cache.internal/${VIDEO_ID}/es`));
});

void test('404 and 502 map to no-captions and upstream-error', async () => {
  const none = wire({}, { caption: () => jsonResponse(stageOnlyJson3) });
  assert.deepEqual(await none.client.fetchCaptions(VIDEO_ID), { kind: 'no-captions' });
  const bad = wire({}, { player: () => new Response('x', { status: 500 }) });
  assert.deepEqual(await bad.client.fetchCaptions(VIDEO_ID), { kind: 'upstream-error', status: 502 });
});

void test('browser-style loopback and capacitor origins are 403 while native succeeds', async () => {
  const env = { ALLOWED_ORIGINS: 'http://localhost:5173,capacitor://localhost' };
  const { client, h } = wire(env);
  for (const origin of ['http://localhost:5173', 'capacitor://localhost']) {
    const res = await handleCaptionRequest(
      new Request(`${PROXY}?v=${VIDEO_ID}`, { headers: { Origin: origin } }),
      env,
      h.deps,
      h.waitUntil,
    );
    assert.equal(res.status, 403);
  }
  assert.deepEqual(await client.fetchCaptions(VIDEO_ID), { kind: 'ok', vtt: expectedVtt });
});

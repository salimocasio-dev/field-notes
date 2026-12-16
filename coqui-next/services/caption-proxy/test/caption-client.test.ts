import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createNativeCaptionClient } from '../src/native/caption-client.ts';
import type { NativeHttpGet, NativeHttpRequest } from '../src/native/native-http.ts';

const PROXY = 'https://proxy.example/captions';
const ID = 'abcdEFGH_-1';

function fake(status: number, data: unknown) {
  const calls: NativeHttpRequest[] = [];
  const http: NativeHttpGet = (r) => {
    calls.push(r);
    return Promise.resolve({ status, headers: {}, data });
  };
  return { http, calls };
}

void test('disabled for undefined, empty and whitespace', async () => {
  for (const proxyUrl of [undefined, '', '  ']) {
    const { http, calls } = fake(200, 'WEBVTT\n');
    const client = createNativeCaptionClient({ proxyUrl, http });
    assert.equal(client.enabled, false);
    assert.deepEqual(await client.fetchCaptions(ID), { kind: 'disabled' });
    assert.equal(calls.length, 0);
  }
});

void test('invalid proxy URLs throw TypeError', () => {
  const { http } = fake(200, '');
  for (const proxyUrl of [
    'http://proxy.example/',
    'https://localhost/x',
    'https://127.0.0.1/',
    'https://user:pw@proxy.example/',
    'https://proxy.example/?a=1',
    'https://proxy.example/#h',
    'https://localhost./',
    'https://[::ffff:127.0.0.1]/',
    'https://[::1]/',
    'garbage',
  ]) {
    assert.throws(() => createNativeCaptionClient({ proxyUrl, http }), TypeError, proxyUrl);
  }
});

void test('request shape: url, headers, timeouts, responseType', async () => {
  const { http, calls } = fake(200, 'WEBVTT\n');
  const client = createNativeCaptionClient({ proxyUrl: PROXY, http, timeoutMs: 1234 });
  assert.equal(client.enabled, true);
  await client.fetchCaptions(` ${ID} `, 'es-MX');
  const call = calls[0];
  assert.ok(call);
  const url = new URL(call.url);
  assert.equal(url.origin + url.pathname, PROXY);
  assert.equal(url.searchParams.get('v'), ID);
  assert.equal(url.searchParams.get('lang'), 'es-MX');
  assert.deepEqual(call.headers, { Accept: 'text/vtt' });
  const keys = Object.keys(call.headers).map((k) => k.toLowerCase());
  for (const banned of ['origin', 'cookie', 'authorization', 'referer']) {
    assert.ok(!keys.includes(banned));
  }
  assert.equal(call.connectTimeout, 1234);
  assert.equal(call.readTimeout, 1234);
  assert.equal(call.responseType, 'text');
});

void test('default timeout is 10000 ms', async () => {
  const { http, calls } = fake(200, 'WEBVTT\n');
  await createNativeCaptionClient({ proxyUrl: PROXY, http }).fetchCaptions(ID);
  assert.equal(calls[0]?.connectTimeout, 10000);
});

void test('invalid id is rejected without a call', async () => {
  const { http, calls } = fake(200, 'WEBVTT\n');
  const client = createNativeCaptionClient({ proxyUrl: PROXY, http });
  assert.deepEqual(await client.fetchCaptions('short'), { kind: 'invalid-request' });
  assert.equal(calls.length, 0);
});

void test('lang normalisation', async () => {
  const { http, calls } = fake(200, 'WEBVTT\n');
  const client = createNativeCaptionClient({ proxyUrl: PROXY, http });
  await client.fetchCaptions(ID);
  await client.fetchCaptions(ID, 'bad lang!');
  await client.fetchCaptions(ID, ' en ');
  const langs = calls.map((c) => new URL(c.url).searchParams.get('lang'));
  assert.deepEqual(langs, ['es', 'es', 'en']);
});

void test('status mapping', async () => {
  const expectations: ReadonlyArray<readonly [number, unknown]> = [
    [400, { kind: 'invalid-request' }],
    [403, { kind: 'forbidden' }],
    [404, { kind: 'no-captions' }],
    [500, { kind: 'upstream-error', status: 500 }],
    [502, { kind: 'upstream-error', status: 502 }],
    [599, { kind: 'upstream-error', status: 599 }],
    [405, { kind: 'bad-response', status: 405 }],
    [301, { kind: 'bad-response', status: 301 }],
    [204, { kind: 'bad-response', status: 204 }],
  ];
  for (const [status, expected] of expectations) {
    const { http } = fake(status, 'x');
    const client = createNativeCaptionClient({ proxyUrl: PROXY, http });
    assert.deepEqual(await client.fetchCaptions(ID), expected, String(status));
  }
});

void test('200 handling: ok, BOM, non-string, non-WEBVTT, oversize', async () => {
  const ok = createNativeCaptionClient({ proxyUrl: PROXY, http: fake(200, 'WEBVTT\n\nx').http });
  assert.deepEqual(await ok.fetchCaptions(ID), { kind: 'ok', vtt: 'WEBVTT\n\nx' });

  const bom = createNativeCaptionClient({ proxyUrl: PROXY, http: fake(200, '﻿WEBVTT\n').http });
  assert.deepEqual(await bom.fetchCaptions(ID), { kind: 'ok', vtt: 'WEBVTT\n' });

  for (const data of [{ a: 1 }, null, 5, '<html>', '﻿﻿WEBVTT']) {
    const c = createNativeCaptionClient({ proxyUrl: PROXY, http: fake(200, data).http });
    assert.deepEqual(await c.fetchCaptions(ID), { kind: 'bad-response', status: 200 });
  }

  const big = createNativeCaptionClient({
    proxyUrl: PROXY,
    http: fake(200, 'WEBVTT\n' + 'é'.repeat(20)).http,
    maxBytes: 30,
  });
  assert.deepEqual(await big.fetchCaptions(ID), { kind: 'bad-response', status: 200 });
});

void test('thrown http maps to network-error', async () => {
  const http: NativeHttpGet = () => Promise.reject(new Error('offline'));
  const client = createNativeCaptionClient({ proxyUrl: PROXY, http });
  assert.deepEqual(await client.fetchCaptions(ID), { kind: 'network-error' });
});

void test('WEBVTT signature must be followed by whitespace or end', async () => {
  const bad = createNativeCaptionClient({ proxyUrl: PROXY, http: fake(200, 'WEBVTTgarbage').http });
  assert.deepEqual(await bad.fetchCaptions(ID), { kind: 'bad-response', status: 200 });
  for (const vtt of ['WEBVTT', 'WEBVTT\n\nx', 'WEBVTT Kind: captions\nx']) {
    const c = createNativeCaptionClient({ proxyUrl: PROXY, http: fake(200, vtt).http });
    assert.deepEqual(await c.fetchCaptions(ID), { kind: 'ok', vtt });
  }
});

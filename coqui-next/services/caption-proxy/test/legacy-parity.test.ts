import assert from 'node:assert/strict';
import { test } from 'node:test';
import { handleCaptionRequest } from '../src/worker/worker.ts';
import { LEGACY_OUTCOMES } from './fixtures/legacy-golden.ts';
import { VIDEO_ID, playerJson, json3Fixture, stageOnlyJson3 } from './fixtures/fixtures.ts';
import { MemoryCache, jsonResponse } from './helpers.ts';

interface Scenario {
  readonly name: string;
  readonly query: string;
  readonly player?: () => Response;
  readonly caption?: () => Response;
}

const scenarios: readonly Scenario[] = [
  { name: 'ok fixture', query: `v=${VIDEO_ID}&lang=es` },
  { name: 'bad id', query: 'v=short' },
  { name: 'bad lang', query: `v=${VIDEO_ID}&lang=not%20valid!!` },
  { name: 'no tracks', query: `v=${VIDEO_ID}`, player: () => jsonResponse({}) },
  { name: 'player 502', query: `v=${VIDEO_ID}`, player: () => new Response('x', { status: 500 }) },
  { name: 'caption 502', query: `v=${VIDEO_ID}`, caption: () => new Response('x', { status: 500 }) },
  { name: 'stage-only 404', query: `v=${VIDEO_ID}`, caption: () => jsonResponse(stageOnlyJson3) },
];

function upstream(s: Scenario): (input: string) => Promise<Response> {
  return (input) =>
    Promise.resolve(
      input.includes('/youtubei/v1/player')
        ? (s.player ? s.player() : jsonResponse(playerJson()))
        : (s.caption ? s.caption() : jsonResponse(json3Fixture)),
    );
}

void test('each recorded legacy outcome has exactly one parity scenario', () => {
  assert.deepEqual(scenarios.map((s) => s.name).sort(), Object.keys(LEGACY_OUTCOMES).sort());
});

void test('restricted worker matches the recorded legacy worker responses', async () => {
  for (const s of scenarios) {
    const golden = LEGACY_OUTCOMES[s.name];
    assert.ok(golden, `${s.name}: recorded legacy outcome`);

    const pending: Promise<unknown>[] = [];
    const res = await handleCaptionRequest(
      new Request(`https://proxy.example/?${s.query}`),
      {},
      { fetch: upstream(s), cache: new MemoryCache() },
      (p) => void pending.push(p),
    );
    await Promise.all(pending);

    assert.equal(res.status, golden.status, `${s.name}: status`);
    assert.equal(await res.text(), golden.body, `${s.name}: body`);
    assert.equal(res.headers.get('Content-Type'), golden.contentType, `${s.name}: content-type`);
  }
});

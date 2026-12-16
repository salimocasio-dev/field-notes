import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { test } from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { handleCaptionRequest } from '../src/worker/worker.ts';
import { VIDEO_ID, playerJson, json3Fixture, stageOnlyJson3 } from './fixtures/fixtures.ts';
import { MemoryCache, jsonResponse } from './helpers.ts';

const LEGACY = fileURLToPath(
  new URL(
    '../../../../coqui/packages/features/feature_video/tool/caption_worker/worker.js',
    import.meta.url,
  ),
);

interface LegacyWorker {
  fetch(request: Request, env: object, ctx: { waitUntil(p: Promise<unknown>): void }): Promise<Response>;
}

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

test('restricted worker matches the legacy worker for native requests', async (t) => {
  if (!existsSync(LEGACY)) {
    t.skip('legacy worker retired');
    return;
  }
  const legacy = (await import(pathToFileURL(LEGACY).href)) as { default: LegacyWorker };
  const g = globalThis as unknown as { fetch: unknown; caches: unknown };
  const originalFetch = g.fetch;
  const originalCaches = g.caches;
  try {
    for (const s of scenarios) {
      const request = () => new Request(`https://proxy.example/?${s.query}`);

      const legacyCache = new MemoryCache();
      g.fetch = upstream(s);
      g.caches = { default: legacyCache };
      const pending: Promise<unknown>[] = [];
      const oldRes = await legacy.default.fetch(request(), {}, { waitUntil: (p) => void pending.push(p) });
      await Promise.all(pending);

      const newPending: Promise<unknown>[] = [];
      const newRes = await handleCaptionRequest(
        request(),
        {},
        { fetch: upstream(s), cache: new MemoryCache() },
        (p) => void newPending.push(p),
      );
      await Promise.all(newPending);

      assert.equal(newRes.status, oldRes.status, `${s.name}: status`);
      assert.equal(await newRes.text(), await oldRes.text(), `${s.name}: body`);
      assert.equal(
        newRes.headers.get('Content-Type'),
        oldRes.headers.get('Content-Type'),
        `${s.name}: content-type`,
      );
    }
  } finally {
    g.fetch = originalFetch;
    g.caches = originalCaches;
  }
});

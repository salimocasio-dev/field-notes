import type { CaptionCache, CaptionWorkerDeps, UpstreamFetch } from '../src/worker/worker.ts';
import { json3Fixture, playerJson } from './fixtures/fixtures.ts';

export interface Call {
  readonly url: string;
  readonly init: RequestInit | undefined;
}

export class MemoryCache implements CaptionCache {
  readonly store = new Map<string, Response>();
  match(key: Request): Promise<Response | undefined> {
    return Promise.resolve(this.store.get(key.url)?.clone());
  }
  put(key: Request, res: Response): Promise<void> {
    this.store.set(key.url, res);
    return Promise.resolve();
  }
}

export interface FakeUpstreamOptions {
  readonly player?: () => Response | Promise<Response>;
  readonly caption?: () => Response | Promise<Response>;
}

export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

export function fakeUpstream(opts: FakeUpstreamOptions = {}): {
  readonly fetch: UpstreamFetch;
  readonly calls: Call[];
} {
  const calls: Call[] = [];
  const fetch: UpstreamFetch = (input, init) => {
    calls.push({ url: input, init });
    if (input.includes('/youtubei/v1/player')) {
      return Promise.resolve(opts.player ? opts.player() : jsonResponse(playerJson()));
    }
    return Promise.resolve(opts.caption ? opts.caption() : jsonResponse(json3Fixture));
  };
  return { fetch, calls };
}

export function makeDeps(opts: FakeUpstreamOptions = {}): {
  readonly deps: CaptionWorkerDeps;
  readonly calls: Call[];
  readonly cache: MemoryCache;
  readonly pending: Promise<unknown>[];
  readonly waitUntil: (p: Promise<unknown>) => void;
} {
  const up = fakeUpstream(opts);
  const cache = new MemoryCache();
  const pending: Promise<unknown>[] = [];
  return {
    deps: { fetch: up.fetch, cache },
    calls: up.calls,
    cache,
    pending,
    waitUntil: (p) => {
      pending.push(p);
    },
  };
}

/** Restricted caption proxy worker (platform-neutral, dependency injected). */

import {
  PARAM_LANG,
  PARAM_VIDEO_ID,
  VTT_CONTENT_TYPE,
  isValidVideoId,
  normalizeLang,
} from '../wire.ts';
import { corsHeaders, decideOrigin, parseAllowedOrigins } from './origin-policy.ts';
import { pickTrack } from './tracks.ts';
import type { CaptionTrack } from './tracks.ts';
import { json3ToWebVtt } from './vtt.ts';

export interface CaptionWorkerEnv {
  readonly ALLOWED_ORIGINS?: string;
}

export interface CaptionCache {
  match(key: Request): Promise<Response | undefined>;
  put(key: Request, res: Response): Promise<void>;
}

export type UpstreamFetch = (input: string, init?: RequestInit) => Promise<Response>;
export type WaitUntil = (p: Promise<unknown>) => void;

export interface CaptionWorkerDeps {
  readonly fetch: UpstreamFetch;
  readonly cache: CaptionCache | null;
}

const IOS_UA = 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3 like Mac OS X)';
const PLAYER_URL = 'https://www.youtube.com/youtubei/v1/player';
const ALLOWED_CAPTION_HOSTS: ReadonlySet<string> = new Set(['www.youtube.com', 'youtube.com']);

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

function text(body: string, status: number, headers: Record<string, string>): Response {
  return new Response(body, { status, headers });
}

function extractTracks(playerJson: unknown): readonly CaptionTrack[] {
  if (!isRecord(playerJson)) return [];
  const captions = playerJson['captions'];
  if (!isRecord(captions)) return [];
  const renderer = captions['playerCaptionsTracklistRenderer'];
  if (!isRecord(renderer)) return [];
  const tracks = renderer['captionTracks'];
  if (!Array.isArray(tracks)) return [];
  return (tracks as unknown[]).filter(isRecord) as CaptionTrack[];
}

function parseCaptionUrl(baseUrl: string): URL | null {
  let url: URL;
  try {
    url = new URL(baseUrl);
  } catch {
    return null;
  }
  if (url.protocol !== 'https:') return null;
  if (!ALLOWED_CAPTION_HOSTS.has(url.hostname)) return null;
  return url;
}

export async function handleCaptionRequest(
  request: Request,
  env: CaptionWorkerEnv,
  deps: CaptionWorkerDeps,
  waitUntil: WaitUntil,
): Promise<Response> {
  const decision = decideOrigin(
    request.headers.get('Origin'),
    parseAllowedOrigins(env.ALLOWED_ORIGINS),
  );
  if (decision.kind === 'blocked') {
    return new Response('Origin not allowed', { status: 403 });
  }
  const cors = corsHeaders(decision);

  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: cors });
  }
  if (request.method !== 'GET') {
    return text('Method not allowed', 405, cors);
  }

  const url = new URL(request.url);
  const videoId = (url.searchParams.get(PARAM_VIDEO_ID) || '').trim();
  if (!isValidVideoId(videoId)) {
    return text('Invalid video id', 400, cors);
  }
  const lang = normalizeLang(url.searchParams.get(PARAM_LANG) || 'es');

  const cacheKey = new Request(
    `https://coqui-caption-cache.internal/${encodeURIComponent(videoId)}/${encodeURIComponent(lang.toLowerCase())}`,
  );
  const cached = deps.cache ? await deps.cache.match(cacheKey) : undefined;
  if (cached) {
    const headers = new Headers(cached.headers);
    for (const [k, v] of Object.entries(cors)) headers.set(k, v);
    return new Response(cached.body, { status: cached.status, headers });
  }

  let playerJson: unknown;
  try {
    const playerResp = await deps.fetch(PLAYER_URL, {
      method: 'POST',
      redirect: 'manual',
      headers: { 'Content-Type': 'application/json', 'User-Agent': IOS_UA },
      body: JSON.stringify({
        context: { client: { clientName: 'IOS', clientVersion: '20.10.4' } },
        videoId,
      }),
    });
    if (!playerResp.ok) return text('Upstream player lookup failed', 502, cors);
    playerJson = await playerResp.json();
  } catch {
    return text('Upstream player lookup failed', 502, cors);
  }

  const track = pickTrack(extractTracks(playerJson), lang);
  const baseUrl = track?.baseUrl;
  if (!track || typeof baseUrl !== 'string' || baseUrl === '') {
    return text('No captions available', 404, cors);
  }

  const captionUrl = parseCaptionUrl(baseUrl);
  if (!captionUrl) return text('Upstream caption fetch failed', 502, cors);
  captionUrl.searchParams.set('fmt', 'json3');

  let vtt: string;
  try {
    const captionResp = await deps.fetch(captionUrl.toString(), {
      headers: { 'User-Agent': IOS_UA },
      redirect: 'manual',
    });
    if (!captionResp.ok) return text('Upstream caption fetch failed', 502, cors);
    vtt = json3ToWebVtt(await captionResp.json());
  } catch {
    return text('Upstream caption fetch failed', 502, cors);
  }
  if (!vtt) return text('No timed captions found', 404, cors);

  const cacheable = new Response(vtt, {
    status: 200,
    headers: {
      'Content-Type': VTT_CONTENT_TYPE,
      'Cache-Control': 'public, max-age=86400',
    },
  });
  if (deps.cache) waitUntil(deps.cache.put(cacheKey, cacheable.clone()));

  const outHeaders = new Headers(cacheable.headers);
  for (const [k, v] of Object.entries(cors)) outHeaders.set(k, v);
  return new Response(vtt, { status: 200, headers: outHeaders });
}

interface CachesGlobal {
  readonly caches?: { readonly default?: CaptionCache };
}

export interface CaptionWorker {
  fetch(
    request: Request,
    env: CaptionWorkerEnv,
    ctx: { waitUntil: WaitUntil },
  ): Promise<Response>;
}

export function createCaptionWorker(deps: Partial<CaptionWorkerDeps> = {}): CaptionWorker {
  return {
    fetch(request, env, ctx) {
      const g = globalThis as unknown as CachesGlobal;
      const resolved: CaptionWorkerDeps = {
        fetch: deps.fetch ?? ((input, init) => globalThis.fetch(input, init)),
        cache: deps.cache !== undefined ? deps.cache : (g.caches?.default ?? null),
      };
      return handleCaptionRequest(request, env, resolved, (p) => ctx.waitUntil(p));
    },
  };
}

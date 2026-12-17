import type { WebPageFetcher } from '@coqui/contracts';
import { isRecord } from '../json-record.ts';
import { isYouTubeVideoId } from '../youtube-links.ts';
import {
  AutoTranscriptException,
  ENABLE_AUTO_TRANSCRIPTS,
  PERSONAL_USE_TRANSCRIPTS,
  type AutoTranscriptProvider,
} from './auto-transcript.ts';
import { parseSubtitles } from './cue-parser.ts';
import type { TranscriptStore } from './transcript-store.ts';

function readCaptionProxyEnv(): string {
  const metaEnv: unknown = Reflect.get(import.meta, 'env');
  if (typeof metaEnv === 'object' && metaEnv !== null) {
    const value: unknown = Reflect.get(metaEnv, 'VITE_COQUI_CAPTION_PROXY_URL');
    if (typeof value === 'string') return value;
  }
  return '';
}

/**
 * Build-time URL for the YouTube caption proxy (`VITE_COQUI_CAPTION_PROXY_URL`).
 * Empty by default so no public endpoint is hardcoded in source.
 */
export const CAPTION_PROXY_URL = readCaptionProxyEnv();

const DEFAULT_RETRY_DELAY_MS = 400;
const DEFAULT_MAX_RETRY_DELAY_MS = 5000;

export class CaptionProxyConfig {
  readonly proxyUrl: string;

  constructor(proxyUrl = CAPTION_PROXY_URL) {
    this.proxyUrl = proxyUrl;
  }

  get parsedUri(): URL | null {
    const trimmed = this.proxyUrl.trim();
    if (trimmed === '') return null;
    try {
      return new URL(trimmed);
    } catch {
      return null;
    }
  }

  get isConfigured(): boolean {
    const uri = this.parsedUri;
    if (uri === null || uri.hostname === '') return false;
    const scheme = uri.protocol.toLowerCase();
    if (scheme === 'https:') return true;
    const host = uri.hostname.toLowerCase();
    return scheme === 'http:' && (host === 'localhost' || host === '127.0.0.1');
  }

  buildRequestUrl(videoId: string, languageCode?: string | null): string {
    if (!this.isConfigured || this.parsedUri === null) {
      throw new AutoTranscriptException('unconfigured', 'Caption proxy URL is not configured.');
    }
    const url = new URL(this.parsedUri.toString());
    url.searchParams.set('v', videoId);
    const lang = (languageCode ?? '').trim();
    if (lang !== '') {
      url.searchParams.set('lang', lang);
    }
    return url.toString();
  }
}

const JSON3_SPACES = /\s+/g;
const STAGE_ONLY_CUE = /^(?:\[[^\]]*\]|\([^)]*\)|♪|♫|\s)+$/;

function decodeHtmlEntities(input: string): string {
  return input
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&');
}

function cleanJson3Text(raw: string): string {
  return decodeHtmlEntities(raw)
    .replaceAll('\r\n', ' ')
    .replaceAll('\r', ' ')
    .replaceAll('\n', ' ')
    .replaceAll('-->', '->')
    .replace(JSON3_SPACES, ' ')
    .trim();
}

function formatVttMs(ms: number): string {
  const clamped = ms < 0 ? 0 : ms;
  const hours = Math.trunc(clamped / 3_600_000);
  const minutes = Math.trunc((clamped % 3_600_000) / 60_000);
  const seconds = Math.trunc((clamped % 60_000) / 1000);
  const millis = clamped % 1000;
  return (
    `${String(hours).padStart(2, '0')}:` +
    `${String(minutes).padStart(2, '0')}:` +
    `${String(seconds).padStart(2, '0')}.` +
    String(millis).padStart(3, '0')
  );
}

interface RawCue {
  readonly startMs: number;
  readonly endMs: number;
  readonly text: string;
}

/**
 * Converts YouTube `json3` caption JSON into clean, non-overlapping WebVTT.
 * Returns `''` when malformed or when no cues are found.
 */
export function youtubeJson3ToWebVtt(rawJson: string): string {
  let decoded: unknown;
  try {
    decoded = JSON.parse(rawJson);
  } catch {
    return '';
  }
  if (!isRecord(decoded)) return '';
  const events = decoded['events'];
  if (!Array.isArray(events)) return '';

  const rawCues: RawCue[] = [];
  for (const item of events) {
    if (!isRecord(item)) continue;
    const startRaw = item['tStartMs'];
    const segs = item['segs'];
    if (typeof startRaw !== 'number' || !Number.isFinite(startRaw) || !Array.isArray(segs)) {
      continue;
    }
    let textBuf = '';
    for (const seg of segs) {
      if (isRecord(seg) && typeof seg['utf8'] === 'string') {
        textBuf += seg['utf8'];
      }
    }
    const text = cleanJson3Text(textBuf);
    if (text === '' || STAGE_ONLY_CUE.test(text)) continue;

    const startMs = Math.max(0, Math.round(startRaw));
    const durRaw = item['dDurationMs'];
    const durationMs =
      typeof durRaw === 'number' && Number.isFinite(durRaw) && durRaw > 0
        ? Math.round(durRaw)
        : 2500;
    rawCues.push({ startMs, endMs: startMs + durationMs, text });
  }

  if (rawCues.length === 0) return '';
  rawCues.sort((a, b) => a.startMs - b.startMs);

  const merged: RawCue[] = [];
  for (const cue of rawCues) {
    const prev = merged[merged.length - 1];
    if (prev !== undefined && prev.text === cue.text && cue.startMs - prev.endMs <= 300) {
      merged[merged.length - 1] = {
        startMs: prev.startMs,
        endMs: Math.max(prev.endMs, cue.endMs),
        text: prev.text,
      };
    } else {
      merged.push(cue);
    }
  }

  const lines: string[] = ['WEBVTT', ''];
  for (let i = 0; i < merged.length; i++) {
    const cue = merged[i];
    if (cue === undefined) continue;
    let endMs = cue.endMs;
    const next = merged[i + 1];
    if (next !== undefined && next.startMs > cue.startMs && endMs > next.startMs) {
      endMs = next.startMs;
    }
    if (endMs <= cue.startMs) {
      endMs = cue.startMs + 250;
    }
    lines.push(`${formatVttMs(cue.startMs)} --> ${formatVttMs(endMs)}`);
    lines.push(cue.text);
    lines.push('');
  }
  return `${lines.join('\n')}\n`;
}

export type CaptionFetchResultLike =
  | { readonly kind: 'ok'; readonly vtt: string }
  | { readonly kind: 'disabled' }
  | { readonly kind: 'invalid-request' }
  | { readonly kind: 'forbidden' }
  | { readonly kind: 'no-captions' }
  | { readonly kind: 'upstream-error'; readonly status: number }
  | { readonly kind: 'bad-response'; readonly status: number }
  | { readonly kind: 'network-error' };

/** Compatible with `@coqui/caption-proxy`'s `NativeCaptionClient`. */
export interface CaptionClientLike {
  readonly enabled: boolean;
  fetchCaptions(videoId: string, lang?: string): Promise<CaptionFetchResultLike>;
}

export type CaptionRetryWait = (delayMs: number) => Promise<void>;

export interface YouTubeCaptionTranscriptProviderOptions {
  readonly fetcher?: WebPageFetcher | undefined;
  readonly captionClient?: CaptionClientLike | undefined;
  readonly store: TranscriptStore;
  readonly config?: CaptionProxyConfig | undefined;
  readonly enabled?: boolean | undefined;
  readonly personalUseTranscripts?: boolean | undefined;
  readonly maxRetries?: number | undefined;
  readonly initialRetryDelayMs?: number | undefined;
  readonly maxRetryDelayMs?: number | undefined;
  readonly wait?: CaptionRetryWait | undefined;
}

const defaultWait: CaptionRetryWait = (delayMs) =>
  new Promise((resolve) => {
    setTimeout(resolve, delayMs);
  });

function isBlockedWebPageError(error: unknown): boolean {
  return error instanceof Error && error.name === 'WebPageBlockedException';
}

export class YouTubeCaptionTranscriptProvider implements AutoTranscriptProvider {
  private readonly fetcher: WebPageFetcher | undefined;
  private readonly captionClient: CaptionClientLike | undefined;
  private readonly store: TranscriptStore;
  readonly config: CaptionProxyConfig;
  readonly enabled: boolean;
  readonly personalUseTranscripts: boolean;
  readonly maxRetries: number;
  readonly initialRetryDelayMs: number;
  readonly maxRetryDelayMs: number;
  private readonly wait: CaptionRetryWait;

  constructor(options: YouTubeCaptionTranscriptProviderOptions) {
    if (options.fetcher === undefined && options.captionClient === undefined) {
      throw new TypeError(
        'YouTubeCaptionTranscriptProvider requires either fetcher or captionClient.',
      );
    }
    this.fetcher = options.fetcher;
    this.captionClient = options.captionClient;
    this.store = options.store;
    this.config = options.config ?? new CaptionProxyConfig();
    this.enabled = options.enabled ?? ENABLE_AUTO_TRANSCRIPTS;
    this.personalUseTranscripts = options.personalUseTranscripts ?? PERSONAL_USE_TRANSCRIPTS;
    const retries = options.maxRetries ?? 1;
    this.maxRetries = retries < 0 ? 0 : retries;
    this.initialRetryDelayMs = options.initialRetryDelayMs ?? DEFAULT_RETRY_DELAY_MS;
    this.maxRetryDelayMs = options.maxRetryDelayMs ?? DEFAULT_MAX_RETRY_DELAY_MS;
    this.wait = options.wait ?? defaultWait;
  }

  private backoffMs(attempt: number): number {
    const shift = Math.min(attempt, 20);
    const raw = this.initialRetryDelayMs * (1 << shift);
    return Math.max(0, Math.min(raw, this.maxRetryDelayMs));
  }

  async generate(
    videoId: string,
    options?: { readonly languageCode?: string | null | undefined },
  ): Promise<string> {
    if (!this.enabled || !this.personalUseTranscripts) {
      throw new AutoTranscriptException('disabled', 'Auto-transcripts are disabled.');
    }

    const cached = this.store.read(videoId);
    if (cached !== null && parseSubtitles(cached).length > 0) {
      return cached;
    }

    if (!isYouTubeVideoId(videoId)) {
      throw new AutoTranscriptException('failed', `Invalid YouTube video id "${videoId}".`);
    }

    const raw =
      this.captionClient !== undefined
        ? await this.fetchViaCaptionClient(this.captionClient, videoId, options?.languageCode)
        : await this.fetchViaWebPageFetcher(videoId, options?.languageCode);

    const normalized = raw.startsWith('{') ? youtubeJson3ToWebVtt(raw) : raw;
    if (parseSubtitles(normalized).length === 0) {
      throw new AutoTranscriptException(
        'emptyTranscript',
        'Caption proxy returned no timed subtitles.',
      );
    }

    const concurrent = this.store.read(videoId);
    if (concurrent !== null && parseSubtitles(concurrent).length > 0) {
      return concurrent;
    }

    await this.store.save(videoId, normalized);
    return normalized;
  }

  private async fetchViaCaptionClient(
    client: CaptionClientLike,
    videoId: string,
    languageCode?: string | null,
  ): Promise<string> {
    if (!client.enabled) {
      throw new AutoTranscriptException('unconfigured', 'Caption proxy URL is not configured.');
    }
    const lang = languageCode?.trim();
    for (let attempt = 0; ; attempt++) {
      const result = await client.fetchCaptions(
        videoId,
        lang !== undefined && lang !== '' ? lang : undefined,
      );
      if (result.kind === 'ok') return result.vtt.trim();
      if (result.kind === 'disabled') {
        throw new AutoTranscriptException('unconfigured', 'Caption proxy URL is not configured.');
      }
      if (result.kind === 'forbidden') {
        throw new AutoTranscriptException('unauthorized', 'Caption proxy rejected the request.');
      }
      if (result.kind === 'no-captions') {
        throw new AutoTranscriptException('emptyTranscript', 'No captions available for video.');
      }
      if (result.kind === 'invalid-request' || result.kind === 'bad-response') {
        throw new AutoTranscriptException('failed', `Caption proxy error: ${result.kind}`);
      }
      if (attempt >= this.maxRetries) {
        throw new AutoTranscriptException('transient', `Caption proxy ${result.kind}.`);
      }
      await this.wait(this.backoffMs(attempt));
    }
  }

  private async fetchViaWebPageFetcher(
    videoId: string,
    languageCode?: string | null,
  ): Promise<string> {
    const fetcher = this.fetcher;
    if (fetcher === undefined) {
      throw new AutoTranscriptException('unconfigured', 'No web page fetcher configured.');
    }
    const url = this.config.buildRequestUrl(videoId, languageCode);
    for (let attempt = 0; ; attempt++) {
      try {
        const page = await fetcher.fetch(url);
        const decoded = new TextDecoder('utf-8', { fatal: false }).decode(page.bytes).trim();
        if (decoded === '') {
          throw new AutoTranscriptException(
            'emptyTranscript',
            'Caption proxy returned an empty response.',
          );
        }
        return decoded;
      } catch (error: unknown) {
        if (isBlockedWebPageError(error)) {
          throw new AutoTranscriptException(
            'unauthorized',
            'Caption proxy blocked by cross-origin policy.',
          );
        }
        if (error instanceof AutoTranscriptException) throw error;
        if (attempt >= this.maxRetries) {
          throw new AutoTranscriptException(
            'transient',
            error instanceof Error ? error.message : String(error),
          );
        }
        await this.wait(this.backoffMs(attempt));
      }
    }
  }
}

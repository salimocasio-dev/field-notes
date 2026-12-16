/** Native (Capacitor) caption adapter: talks to the proxy without an Origin header. */

import { isLoopbackHost } from '../loopback.ts';
import { PARAM_LANG, PARAM_VIDEO_ID, isValidVideoId, normalizeLang } from '../wire.ts';
import type { NativeHttpGet } from './native-http.ts';

export interface NativeCaptionClientConfig {
  readonly proxyUrl: string | undefined;
  readonly http: NativeHttpGet;
  readonly timeoutMs?: number;
  readonly maxBytes?: number;
}

export type CaptionFetchResult =
  | { readonly kind: 'ok'; readonly vtt: string }
  | { readonly kind: 'disabled' }
  | { readonly kind: 'invalid-request' }
  | { readonly kind: 'forbidden' }
  | { readonly kind: 'no-captions' }
  | { readonly kind: 'upstream-error'; readonly status: number }
  | { readonly kind: 'bad-response'; readonly status: number }
  | { readonly kind: 'network-error' };

export interface NativeCaptionClient {
  readonly enabled: boolean;
  fetchCaptions(videoId: string, lang?: string): Promise<CaptionFetchResult>;
}

const DEFAULT_TIMEOUT_MS = 10000;
const DEFAULT_MAX_BYTES = 2_000_000;
const BOM = '﻿';

function validateProxyUrl(raw: string): URL {
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    throw new TypeError('Caption proxy URL is not a valid URL');
  }
  if (url.protocol !== 'https:') throw new TypeError('Caption proxy URL must use https');
  if (url.username !== '' || url.password !== '') {
    throw new TypeError('Caption proxy URL must not contain credentials');
  }
  if (url.search !== '' || url.hash !== '') {
    throw new TypeError('Caption proxy URL must not contain a query or fragment');
  }
  if (isLoopbackHost(url.hostname)) {
    throw new TypeError('Caption proxy URL must not point at a loopback host');
  }
  return url;
}

export function createNativeCaptionClient(
  config: NativeCaptionClientConfig,
): NativeCaptionClient {
  const rawUrl = config.proxyUrl?.trim() ?? '';
  if (rawUrl === '') {
    return {
      enabled: false,
      fetchCaptions: () => Promise.resolve({ kind: 'disabled' }),
    };
  }
  const proxyUrl = validateProxyUrl(rawUrl);
  const timeoutMs = config.timeoutMs ?? DEFAULT_TIMEOUT_MS;
  const maxBytes = config.maxBytes ?? DEFAULT_MAX_BYTES;

  return {
    enabled: true,
    async fetchCaptions(videoId: string, lang?: string): Promise<CaptionFetchResult> {
      const id = videoId.trim();
      if (!isValidVideoId(id)) return { kind: 'invalid-request' };
      const url = new URL(proxyUrl);
      url.searchParams.set(PARAM_VIDEO_ID, id);
      url.searchParams.set(PARAM_LANG, normalizeLang(lang));

      let response;
      try {
        response = await config.http({
          url: url.toString(),
          headers: { Accept: 'text/vtt' },
          connectTimeout: timeoutMs,
          readTimeout: timeoutMs,
          responseType: 'text',
        });
      } catch {
        return { kind: 'network-error' };
      }

      const status = response.status;
      if (status === 200) {
        const data = response.data;
        if (typeof data !== 'string') return { kind: 'bad-response', status };
        const vtt = data.startsWith(BOM) ? data.slice(1) : data;
        if (vtt !== 'WEBVTT' && !/^WEBVTT[ \t\r\n]/.test(vtt)) return { kind: 'bad-response', status };
        if (new TextEncoder().encode(vtt).byteLength > maxBytes) {
          return { kind: 'bad-response', status };
        }
        return { kind: 'ok', vtt };
      }
      if (status === 400) return { kind: 'invalid-request' };
      if (status === 403) return { kind: 'forbidden' };
      if (status === 404) return { kind: 'no-captions' };
      if (status >= 500 && status <= 599) return { kind: 'upstream-error', status };
      return { kind: 'bad-response', status };
    },
  };
}

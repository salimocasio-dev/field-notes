import { isYouTubeVideoId } from '../youtube-links.ts';

export const COQUI_APP_ID = 'dev.salimocasio.coqui';
export const DEFAULT_APP_IDENTITY_ORIGIN = 'https://dev.salimocasio.coqui';
export const YOUTUBE_NOCOOKIE_HOST = 'https://www.youtube-nocookie.com';
export const YOUTUBE_STANDARD_HOST = 'https://www.youtube.com';

export type YouTubeEmbedHost = typeof YOUTUBE_NOCOOKIE_HOST | typeof YOUTUBE_STANDARD_HOST;

const ALLOWED_EMBED_HOSTS: ReadonlySet<string> = new Set([
  YOUTUBE_NOCOOKIE_HOST,
  YOUTUBE_STANDARD_HOST,
]);

const IPV4_LITERAL = /^\d{1,3}(?:\.\d{1,3}){3}$/;
const BLOCKED_HOST_SUFFIXES = ['.localhost', '.local', '.internal', '.arpa'] as const;

function isLoopbackOrIpHost(hostname: string): boolean {
  const host = hostname.toLowerCase();
  if (host === '' || host === 'localhost') return true;
  if (BLOCKED_HOST_SUFFIXES.some((suffix) => host.endsWith(suffix))) return true;
  if (!host.includes('.')) return true;
  if (IPV4_LITERAL.test(host)) return true;
  if (host.includes(':') || host.startsWith('[') || host.endsWith(']')) return true;
  return false;
}

/**
 * Validates that `origin` is a strict HTTPS domain origin suitable for the
 * YouTube mobile embed `Referer` / `origin` identity (preventing Error 153).
 * Rejects `capacitor://`, `ionic://`, `file://`, `http://`, `localhost`,
 * IP literals, credentials, paths, queries, and fragments.
 */
export function validateAppIdentityOrigin(origin: string): string {
  const trimmed = origin.trim();
  if (trimmed === '' || trimmed.includes('?') || trimmed.includes('#')) {
    throw new TypeError('App identity origin must be a bare https origin.');
  }
  let url: URL;
  try {
    url = new URL(trimmed);
  } catch {
    throw new TypeError('App identity origin is not a valid URL.');
  }
  if (url.protocol !== 'https:') {
    throw new TypeError('App identity origin must use https.');
  }
  if (url.username !== '' || url.password !== '') {
    throw new TypeError('App identity origin must not contain credentials.');
  }
  if (url.pathname !== '/' || url.search !== '' || url.hash !== '') {
    throw new TypeError('App identity origin must not contain a path, query, or fragment.');
  }
  if (isLoopbackOrIpHost(url.hostname)) {
    throw new TypeError('App identity origin must be a non-loopback domain host.');
  }
  return url.origin;
}

/**
 * Resolves the web embed origin from `locationOrigin` when running on a
 * standard `http:` or `https:` page, falling back to `DEFAULT_APP_IDENTITY_ORIGIN`.
 */
export function resolveWebEmbedOrigin(locationOrigin?: string): string {
  const trimmed = locationOrigin?.trim() ?? '';
  if (trimmed === '' || trimmed === 'null') {
    return DEFAULT_APP_IDENTITY_ORIGIN;
  }
  try {
    const url = new URL(trimmed);
    if ((url.protocol === 'http:' || url.protocol === 'https:') && url.hostname !== '') {
      return url.origin;
    }
  } catch {
    // Fall through to default app identity origin.
  }
  return DEFAULT_APP_IDENTITY_ORIGIN;
}

export interface BuildYouTubeEmbedUrlOptions {
  readonly videoId: string;
  readonly captionLanguage: string;
  readonly host?: YouTubeEmbedHost | undefined;
  readonly origin: string;
  readonly autoPlay?: boolean | undefined;
}

/**
 * Builds the YouTube embed URL preserving YouTube's own controls, logo, and
 * native subtitles in any language (never restricting available tracks).
 */
export function buildYouTubeEmbedUrl(options: BuildYouTubeEmbedUrlOptions): string {
  const videoId = options.videoId.trim();
  if (!isYouTubeVideoId(videoId)) {
    throw new TypeError(`Invalid YouTube video id "${options.videoId}".`);
  }
  const host = options.host ?? YOUTUBE_NOCOOKIE_HOST;
  if (!ALLOWED_EMBED_HOSTS.has(host)) {
    throw new TypeError(`Unsupported YouTube embed host "${host}".`);
  }
  let originUrl: URL;
  try {
    originUrl = new URL(options.origin.trim());
  } catch {
    throw new TypeError(`Invalid embed origin "${options.origin}".`);
  }
  if (
    (originUrl.protocol !== 'http:' && originUrl.protocol !== 'https:') ||
    originUrl.origin === 'null'
  ) {
    throw new TypeError(`Embed origin must use http or https: "${options.origin}".`);
  }

  const embed = new URL(`${host}/embed/${videoId}`);
  embed.searchParams.set('enablejsapi', '1');
  embed.searchParams.set('controls', '1');
  embed.searchParams.set('cc_load_policy', '1');
  const captionLang = options.captionLanguage.trim();
  if (captionLang !== '') {
    embed.searchParams.set('cc_lang_pref', captionLang);
  }
  embed.searchParams.set('playsinline', '1');
  embed.searchParams.set('rel', '0');
  embed.searchParams.set('origin', originUrl.origin);
  embed.searchParams.set('widget_referrer', originUrl.origin);
  if (options.autoPlay === true) {
    embed.searchParams.set('autoplay', '1');
  }
  return embed.toString();
}

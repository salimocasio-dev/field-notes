// video_link.dart: YouTube links, the video id a pasted link names.
// Dart reads the link with `Uri.parse`; `URL` is not part of the ES library the contracts
// compile against, so the small part of `Uri` these rules use is written out below.

const VIDEO_ID_PATTERN = /^[A-Za-z0-9_-]{11}$/;
const PLAYLIST_ID_PATTERN = /^[A-Za-z0-9_-]{13,64}$/;
const LINK_PATTERN = /^([A-Za-z][A-Za-z0-9+.-]*):\/\/([^/\\?#]*)([^?#]*)(?:\?([^#]*))?(?:#.*)?$/;

const SHORT_HOSTS: ReadonlySet<string> = new Set(['youtu.be', 'www.youtu.be']);
const YOUTUBE_HOSTS: ReadonlySet<string> = new Set([
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'music.youtube.com',
]);
const VIDEO_SEGMENTS: ReadonlySet<string> = new Set(['shorts', 'embed', 'live']);

// video_link.dart: isYouTubeVideoId
/** Whether `id` has the shape of a YouTube video id (11 letters, digits, `-` or `_`). */
export function isYouTubeVideoId(id: string): boolean {
  return VIDEO_ID_PATTERN.test(id);
}

// video_link.dart: isYouTubePlaylistId
/**
 * Whether `id` has the shape of a YouTube playlist id (13 to 64 letters, digits, `-` or
 * `_`; any prefix: PL, UU, FL, OL, RD...).
 */
export function isYouTubePlaylistId(id: string): boolean {
  return PLAYLIST_ID_PATTERN.test(id);
}

interface ParsedLink {
  readonly host: string;
  readonly segments: readonly string[];
  readonly rawQuery: string;
}

/** Dart `Uri.parse` plus the scheme check; null where Dart throws or the scheme is not http(s). */
function parseLink(link: string): ParsedLink | null {
  let text = link.trim();
  if (text === '') return null;
  if (!text.includes('://')) text = `https://${text}`;
  const match = LINK_PATTERN.exec(text);
  if (match === null) return null;
  const scheme = (match[1] ?? '').toLowerCase();
  if (scheme !== 'https' && scheme !== 'http') return null;
  const authority = match[2] ?? '';
  const hostAndPort = authority.slice(authority.lastIndexOf('@') + 1);
  const portStart = hostAndPort.lastIndexOf(':');
  const host = portStart < 0 ? hostAndPort : hostAndPort.slice(0, portStart);
  const port = portStart < 0 ? '' : hostAndPort.slice(portStart + 1);
  if (!/^\d*$/.test(port)) return null;
  const segments: string[] = [];
  // A backslash is a path separator in an http(s) address, as the WHATWG URL reads it.
  for (const raw of (match[3] ?? '').replaceAll('\\', '/').split('/')) {
    if (raw === '') continue;
    const decoded = decode(raw, false);
    if (decoded === null) return null;
    // RFC 3986 remove_dot_segments.
    if (decoded === '.') continue;
    if (decoded === '..') {
      segments.pop();
      continue;
    }
    segments.push(decoded);
  }
  return { host: host.toLowerCase(), segments, rawQuery: match[4] ?? '' };
}

function decode(part: string, plusIsSpace: boolean): string | null {
  try {
    return decodeURIComponent(plusIsSpace ? part.replaceAll('+', ' ') : part);
  } catch {
    return null;
  }
}

/** Dart `Uri.queryParameters[name]`: the last value wins. Null when absent or undecodable. */
function queryParameter(rawQuery: string, name: string): string | null {
  let found: string | null = null;
  for (const pair of rawQuery.split('&')) {
    if (pair === '') continue;
    const eq = pair.indexOf('=');
    const key = decode(eq < 0 ? pair : pair.slice(0, eq), true);
    const value = decode(eq < 0 ? '' : pair.slice(eq + 1), true);
    if (key === null || value === null) return null;
    if (key === name) found = value;
  }
  return found;
}

// video_link.dart: youTubeVideoId
/**
 * The video id in a YouTube link, or null when `link` is not a link to one YouTube video.
 *
 * Takes `youtube.com/watch?v=<id>`, `youtu.be/<id>`, `youtube.com/shorts/<id>`,
 * `youtube.com/embed/<id>` and `youtube.com/live/<id>`, with or without `https://`,
 * `www.`, `m.` or `music.`, and with other parameters (`&t=30s`, `?si=...`). Never
 * throws: a link it cannot read gives null.
 */
export function youTubeVideoId(link: string): string | null {
  const parsed = parseLink(link);
  if (parsed === null) return null;
  const { host, segments } = parsed;
  let id: string | null = null;
  if (SHORT_HOSTS.has(host)) {
    if (segments.length === 1) id = segments[0] ?? null;
  } else if (YOUTUBE_HOSTS.has(host)) {
    const first = segments[0];
    if (segments.length === 1 && first === 'watch') {
      id = queryParameter(parsed.rawQuery, 'v');
    } else if (segments.length === 2 && first !== undefined && VIDEO_SEGMENTS.has(first)) {
      id = segments[1] ?? null;
    }
  }
  return id !== null && isYouTubeVideoId(id) ? id : null;
}

// video_link.dart: youTubePlaylistId
/**
 * The playlist id (`list=`) in a YouTube link, or null when `link` has none.
 *
 * Takes `youtube.com/playlist?list=<id>`, `youtube.com/watch?v=<id>&list=<id>` and
 * `youtu.be/<id>?list=<id>`, with or without `https://`, `www.`, `m.` or `music.`.
 * Never throws: a link it cannot read gives null.
 */
export function youTubePlaylistId(link: string): string | null {
  const parsed = parseLink(link);
  if (parsed === null) return null;
  const { host, segments } = parsed;
  let ok = false;
  if (SHORT_HOSTS.has(host)) {
    ok = segments.length === 1;
  } else if (YOUTUBE_HOSTS.has(host)) {
    const first = segments[0];
    ok = segments.length === 1 && (first === 'watch' || first === 'playlist');
  }
  if (!ok) return null;
  const id = queryParameter(parsed.rawQuery, 'list');
  return id !== null && isYouTubePlaylistId(id) ? id : null;
}

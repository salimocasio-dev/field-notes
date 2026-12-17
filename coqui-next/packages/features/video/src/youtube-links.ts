const VIDEO_ID_PATTERN = /^[A-Za-z0-9_-]{11}$/;
const PLAYLIST_ID_PATTERN = /^[A-Za-z0-9_-]{13,64}$/;

const SHORT_HOSTS = new Set(['youtu.be', 'www.youtu.be']);
const YOUTUBE_HOSTS = new Set([
  'youtube.com',
  'www.youtube.com',
  'm.youtube.com',
  'music.youtube.com',
]);
const VIDEO_SEGMENTS = new Set(['shorts', 'embed', 'live']);

/**
 * Whether `id` has the shape of a YouTube video id (11 letters, digits, `-`
 * or `_`).
 */
export function isYouTubeVideoId(id: string): boolean {
  return VIDEO_ID_PATTERN.test(id);
}

/**
 * Whether `id` has the shape of a YouTube playlist id (13 to 64 letters,
 * digits, `-` or `_`; any prefix: PL, UU, FL, OL, RD...).
 */
export function isYouTubePlaylistId(id: string): boolean {
  return PLAYLIST_ID_PATTERN.test(id);
}

function parseYouTubeUrl(link: string): URL | null {
  const trimmed = link.trim();
  if (trimmed === '') return null;
  const normalized = trimmed.includes('://') ? trimmed : `https://${trimmed}`;
  try {
    const url = new URL(normalized);
    if (url.protocol !== 'https:' && url.protocol !== 'http:') return null;
    return url;
  } catch {
    return null;
  }
}

/**
 * The video id in a YouTube link, or null when `link` is not a link to one
 * YouTube video.
 *
 * Takes `youtube.com/watch?v=<id>`, `youtu.be/<id>`, `youtube.com/shorts/<id>`,
 * `youtube.com/embed/<id>` and `youtube.com/live/<id>`, with or without
 * `https://`, `www.`, `m.` or `music.`, and with other parameters (`&t=30s`,
 * `?si=...`). Never throws: a link it cannot read gives null.
 */
export function youTubeVideoId(link: string): string | null {
  const url = parseYouTubeUrl(link);
  if (url === null) return null;
  const host = url.hostname.toLowerCase();
  const segments = url.pathname.split('/').filter((segment) => segment !== '');
  let id: string | null = null;
  if (SHORT_HOSTS.has(host)) {
    if (segments.length === 1) {
      id = segments[0] ?? null;
    }
  } else if (YOUTUBE_HOSTS.has(host)) {
    const first = segments[0];
    if (segments.length === 1 && first === 'watch') {
      id = url.searchParams.get('v');
    } else if (segments.length === 2 && first !== undefined && VIDEO_SEGMENTS.has(first)) {
      id = segments[1] ?? null;
    }
  }
  return id !== null && isYouTubeVideoId(id) ? id : null;
}

/**
 * The playlist id (`list=`) in a YouTube link, or null when `link` has none.
 *
 * Takes `youtube.com/playlist?list=<id>`, `youtube.com/watch?v=<id>&list=<id>`
 * and `youtu.be/<id>?list=<id>`, with or without `https://`, `www.`, `m.` or
 * `music.`. Never throws: a link it cannot read gives null.
 */
export function youTubePlaylistId(link: string): string | null {
  const url = parseYouTubeUrl(link);
  if (url === null) return null;
  const host = url.hostname.toLowerCase();
  const segments = url.pathname.split('/').filter((segment) => segment !== '');
  let ok = false;
  if (SHORT_HOSTS.has(host)) {
    ok = segments.length === 1;
  } else if (YOUTUBE_HOSTS.has(host)) {
    const first = segments[0];
    ok = segments.length === 1 && (first === 'watch' || first === 'playlist');
  }
  if (!ok) return null;
  const id = url.searchParams.get('list');
  return id !== null && isYouTubePlaylistId(id) ? id : null;
}

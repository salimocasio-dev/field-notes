import type { ExternalUrlOpener } from '@coqui/contracts';
import { isYouTubePlaylistId } from './youtube-links.ts';

/** Standard medium-quality YouTube thumbnail URL for `videoId`. */
export function youTubeThumbnailUrl(videoId: string): string {
  return `https://i.ytimg.com/vi/${videoId}/mqdefault.jpg`;
}

/** Watch URL for `videoId`, optionally carrying a valid `playlistId`. */
export function youTubeVideoUrl(
  videoId: string,
  playlistId?: string | null,
): string {
  const url = new URL('https://www.youtube.com/watch');
  url.searchParams.set('v', videoId);
  if (playlistId !== undefined && playlistId !== null && isYouTubePlaylistId(playlistId)) {
    url.searchParams.set('list', playlistId);
  }
  return url.toString();
}

/**
 * Playlist URL when `playlistId` is a YouTube `list=` id, else a YouTube
 * search for `title`, else YouTube's home page.
 */
export function youTubePlaylistUrl(options?: {
  readonly playlistId?: string | null | undefined;
  readonly title?: string | null | undefined;
}): string {
  const playlistId = options?.playlistId;
  if (playlistId !== undefined && playlistId !== null && isYouTubePlaylistId(playlistId)) {
    const url = new URL('https://www.youtube.com/playlist');
    url.searchParams.set('list', playlistId);
    return url.toString();
  }
  const query = options?.title?.trim() ?? '';
  if (query !== '') {
    const url = new URL('https://www.youtube.com/results');
    url.searchParams.set('search_query', query);
    return url.toString();
  }
  return 'https://www.youtube.com/';
}

/**
 * Clipboard fallback `ExternalUrlOpener` used when no external URL opener is
 * available or when opening fails: copies `url` to the clipboard so the
 * learner can open it.
 */
export const defaultOpenExternalUrl: ExternalUrlOpener = async (url: string): Promise<boolean> => {
  try {
    const nav: unknown = Reflect.get(globalThis, 'navigator');
    if (typeof nav !== 'object' || nav === null) return false;
    const clipboard: unknown = Reflect.get(nav, 'clipboard');
    if (typeof clipboard !== 'object' || clipboard === null) return false;
    const writeText: unknown = Reflect.get(clipboard, 'writeText');
    if (typeof writeText !== 'function') return false;
    const result: unknown = Reflect.apply(writeText, clipboard, [url]);
    if (result instanceof Promise) {
      await result;
    }
    return true;
  } catch {
    return false;
  }
};

/**
 * Opens `url` via `opener` when provided, falling back to `fallback`
 * (defaulting to `defaultOpenExternalUrl`) if `opener` is null/undefined,
 * returns false, or rejects.
 *
 * Returns `true` when `fallback` handled the URL (so the caller can show
 * `VIDEO_WORDING.youTubeLinkCopied`), and `false` when `opener` succeeded
 * or when neither could handle the URL. Never throws.
 */
export async function openExternalUrlWithFallback(
  url: string,
  options?: {
    readonly opener?: ExternalUrlOpener | null | undefined;
    readonly fallback?: ExternalUrlOpener | undefined;
  },
): Promise<boolean> {
  const opener = options?.opener;
  if (opener !== undefined && opener !== null) {
    try {
      if (await opener(url)) return false;
    } catch {
      // Fall through to the clipboard fallback.
    }
  }
  const fallback = options?.fallback ?? defaultOpenExternalUrl;
  try {
    return await fallback(url);
  } catch {
    return false;
  }
}

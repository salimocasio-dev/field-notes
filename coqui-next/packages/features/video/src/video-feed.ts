import { levelDistance } from './learner.ts';
import type { Playlist } from './playlists/playlist-registry.ts';

/** One playlist card of the feed. */
export interface FeedEntry {
  readonly playlist: Playlist;
  /** Best score among the playlist's transcribed videos; null/undefined: none scored. */
  readonly knownPercent?: number | null | undefined;
}

function sweetDistance(percent: number): number {
  if (percent < 95) return 95 - percent;
  if (percent > 98) return percent - 98;
  return 0;
}

/**
 * Suggest only playlists with videos. Rank by distance from the 95–98% sweet
 * spot, then unscored playlists by CEFR distance when `learnerLevel` is known.
 * Ties keep registry order.
 */
export function rankFeed(
  entries: readonly FeedEntry[],
  learnerLevel: string | null,
): readonly FeedEntry[] {
  const indexed = entries
    .map((entry, index) => ({ index, entry }))
    .filter(({ entry }) => entry.playlist.items.length > 0);

  indexed.sort((a, b) => {
    const sa = a.entry.knownPercent ?? null;
    const sb = b.entry.knownPercent ?? null;
    if (sa !== null && sb !== null) {
      const diff = sweetDistance(sa) - sweetDistance(sb);
      return diff !== 0 ? diff : a.index - b.index;
    }
    if (sa !== null) return -1;
    if (sb !== null) return 1;
    if (learnerLevel !== null) {
      const la = levelDistance(a.entry.playlist.cefrLevel, learnerLevel);
      const lb = levelDistance(b.entry.playlist.cefrLevel, learnerLevel);
      if (la !== lb) return la - lb;
    }
    return a.index - b.index;
  });

  return indexed.map((item) => item.entry);
}

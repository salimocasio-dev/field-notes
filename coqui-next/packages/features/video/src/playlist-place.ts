import type { KeyValueStore } from '@coqui/contracts';
import { isRecord } from './json-record.ts';
import type { Playlist } from './playlists/playlist-registry.ts';
import { notifyVideoStoreChanged } from './video-store-changes.ts';

const STORAGE_KEY = 'playlist_places';

/**
 * Persists the last opened `videoId` per playlist in `video` storage so the
 * playlist screen shows `Continue · X of N` and highlights `You are here`.
 */
export class PlaylistPlaceStore {
  private readonly store: KeyValueStore;

  constructor(store: KeyValueStore) {
    this.store = store;
  }

  private readAll(): Map<string, string> {
    const raw = this.store.read(STORAGE_KEY);
    if (raw === null || raw === '') return new Map();
    let decoded: unknown;
    try {
      decoded = JSON.parse(raw);
    } catch {
      return new Map();
    }
    if (!isRecord(decoded)) return new Map();
    const map = new Map<string, string>();
    for (const [key, value] of Object.entries(decoded)) {
      if (key !== '' && typeof value === 'string' && value !== '') {
        map.set(key, value);
      }
    }
    return map;
  }

  /**
   * Returns the stored `videoId` for `playlistId` (or `alternateId` if
   * present), or `null` when missing or unreadable.
   */
  read(playlistId: string, alternateId?: string | null): string | null {
    const map = this.readAll();
    return map.get(playlistId) ?? (alternateId != null ? (map.get(alternateId) ?? null) : null);
  }

  /**
   * Saves `videoId` under canonical `playlistId` and removes any stale
   * `alternateId` key when different.
   */
  async save(
    playlistId: string,
    videoId: string,
    options?: { readonly alternateId?: string | null | undefined },
  ): Promise<void> {
    const alternateId = options?.alternateId ?? null;
    const map = this.readAll();
    if (
      map.get(playlistId) === videoId &&
      (alternateId === null || alternateId === playlistId || !map.has(alternateId))
    ) {
      return;
    }
    map.set(playlistId, videoId);
    if (alternateId !== null && alternateId !== playlistId) {
      map.delete(alternateId);
    }
    await this.store.write(STORAGE_KEY, JSON.stringify(Object.fromEntries(map)));
    notifyVideoStoreChanged(this.store);
  }

  /**
   * Returns the 0-based index of the saved video in `playlist`, or `-1` if
   * none or no longer in `playlist`.
   */
  indexFor(playlist: Playlist): number {
    const videoId = this.read(playlist.youTubePlaylistId ?? playlist.id, playlist.id);
    if (videoId === null) return -1;
    return playlist.items.findIndex((item) => item.videoId === videoId);
  }
}

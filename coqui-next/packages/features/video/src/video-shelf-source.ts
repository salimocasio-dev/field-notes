import type { KeyValueStore, ProgressStore, Subscribable } from '@coqui/contracts';
import { CEFR_LEVELS, learnerCefrLevel } from './learner.ts';
import { PlaylistPlaceStore } from './playlist-place.ts';
import {
  ENABLE_PENDING_PERMISSION_PLAYLISTS,
  PLAYLISTS,
  enabledPlaylists,
  playlistFor,
  type Playlist,
  type VideoItem,
} from './playlists/playlist-registry.ts';
import { rankFeed } from './video-feed.ts';
import { VideoShelf, type SavedItem } from './video-shelf.ts';
import { videoStoreChanges } from './video-store-changes.ts';
import { VideoWatchProgressStore, type VideoWatchProgress } from './video-watch-progress.ts';
import { isYouTubeVideoId } from './youtube-links.ts';

export const VIDEO_SHELF_KINDS = ['video', 'playlist'] as const;
export type VideoShelfKind = (typeof VIDEO_SHELF_KINDS)[number];

export interface VideoShelfCard {
  readonly id: string;
  readonly kind: VideoShelfKind;
  readonly title: string;
  readonly thumbnailVideoId: string | null;
  readonly openVideoId: string | null;
  readonly playlistId: string | null;
  readonly durationSeconds?: number | null | undefined;
  readonly watchedSeconds?: number | null | undefined;
  readonly totalMinutes?: number | null | undefined;
  readonly watchedMinutes?: number | null | undefined;
  readonly videoCount?: number | null | undefined;
  readonly watchedCount?: number | null | undefined;
  readonly cefrLevel?: string | null | undefined;
  readonly accent?: string | null | undefined;
  readonly suggested: boolean;
}

export interface VideoShelfData {
  readonly cards: readonly VideoShelfCard[];
  readonly hasSaved: boolean;
}

export const EMPTY_VIDEO_SHELF_DATA: VideoShelfData = Object.freeze({
  cards: Object.freeze([]),
  hasSaved: false,
});

export interface VideoShelfSource {
  readonly shelf: VideoShelfData;
  readonly changes: Subscribable<void>;
}

export interface CreateVideoShelfSourceOptions {
  readonly storage?: ((space: string) => KeyValueStore) | undefined;
  readonly videoStore?: KeyValueStore | undefined;
  readonly progress?: ProgressStore | undefined;
  readonly learnerLevel?: (() => string | null) | undefined;
  readonly languageCode?: (() => string | null) | undefined;
  readonly playlists?: readonly Playlist[] | undefined;
  readonly enablePending?: boolean | undefined;
}

export function createVideoShelfSource(
  options: CreateVideoShelfSourceOptions,
): VideoShelfSource {
  const store = options.videoStore ?? options.storage?.('video');
  if (store === undefined) {
    throw new TypeError('createVideoShelfSource requires either storage or videoStore.');
  }
  return new RegistryVideoShelfSource({
    store,
    progress: options.progress,
    learnerLevel: options.learnerLevel,
    languageCode: options.languageCode,
    playlists: options.playlists,
    enablePending: options.enablePending,
  });
}

function clampInt(value: number, min: number, max: number): number {
  return Math.min(Math.max(value, min), max);
}

export interface RegistryVideoShelfSourceOptions {
  readonly store: KeyValueStore;
  readonly progress?: ProgressStore | undefined;
  readonly learnerLevel?: (() => string | null) | undefined;
  readonly languageCode?: (() => string | null) | undefined;
  readonly playlists?: readonly Playlist[] | undefined;
  readonly enablePending?: boolean | undefined;
}

export class RegistryVideoShelfSource implements VideoShelfSource {
  private readonly store: KeyValueStore;
  private readonly progress: ProgressStore | undefined;
  private readonly learnerLevelFn: (() => string | null) | undefined;
  private readonly languageCodeFn: (() => string | null) | undefined;
  private readonly playlists: readonly Playlist[];
  private readonly enablePending: boolean;
  private readonly videoShelf: VideoShelf;
  private readonly watchProgress: VideoWatchProgressStore;
  private readonly listeners = new Set<() => void>();
  private unsubStore: (() => void) | null = null;
  private unsubProgress: (() => void) | null = null;

  constructor(options: RegistryVideoShelfSourceOptions) {
    this.store = options.store;
    this.progress = options.progress;
    this.learnerLevelFn = options.learnerLevel;
    this.languageCodeFn = options.languageCode;
    this.playlists = options.playlists ?? PLAYLISTS;
    this.enablePending = options.enablePending ?? ENABLE_PENDING_PERMISSION_PLAYLISTS;
    this.videoShelf = new VideoShelf(this.store);
    this.watchProgress = new VideoWatchProgressStore(this.store);
  }

  readonly changes: Subscribable<void> = {
    subscribe: (listener: () => void): (() => void) => {
      const wasEmpty = this.listeners.size === 0;
      this.listeners.add(listener);
      if (wasEmpty) this.attach();
      return () => {
        this.listeners.delete(listener);
        if (this.listeners.size === 0) this.detach();
      };
    },
  };

  private attach(): void {
    this.unsubStore ??= videoStoreChanges(this.store).subscribe(() => {
      this.emitChange();
    });
    if (this.progress !== undefined && this.unsubProgress === null) {
      try {
        this.unsubProgress = this.progress.changes.subscribe(() => {
          this.emitChange();
        });
      } catch {
        // Never allow an upstream stream accessor failure to surface.
      }
    }
  }

  private detach(): void {
    this.unsubStore?.();
    this.unsubStore = null;
    this.unsubProgress?.();
    this.unsubProgress = null;
  }

  private emitChange(): void {
    for (const listener of [...this.listeners]) {
      try {
        listener();
      } catch {
        // Broadcast listeners never break other listeners.
      }
    }
  }

  get shelf(): VideoShelfData {
    try {
      const saved = this.videoShelf.read();
      if (saved.length > 0) {
        return this.buildSavedShelf(saved);
      }
      return this.buildSuggestedShelf();
    } catch {
      return EMPTY_VIDEO_SHELF_DATA;
    }
  }

  private buildSavedShelf(saved: readonly SavedItem[]): VideoShelfData {
    const watchMap = this.watchProgress.readAll();
    const places = new PlaylistPlaceStore(this.store);
    const enabled = enabledPlaylists({
      all: this.playlists,
      enablePending: this.enablePending,
    });
    const cards: VideoShelfCard[] = [];
    const seen = new Set<string>();

    for (const item of saved) {
      if (item.kind === 'video') {
        const dedupKey = `video:${item.id}`;
        if (seen.has(dedupKey)) continue;
        seen.add(dedupKey);
        cards.push(this.buildSavedVideoCard(item.id, enabled, watchMap));
      } else {
        const playlist = playlistFor(item.id, {
          all: this.playlists,
          enablePending: this.enablePending,
        });
        const dedupKey = `playlist:${playlist?.youTubePlaylistId ?? playlist?.id ?? item.id}`;
        if (seen.has(dedupKey)) continue;
        seen.add(dedupKey);
        cards.push(this.buildSavedPlaylistCard(item.id, playlist, places, watchMap));
      }
    }

    return { cards: Object.freeze(cards), hasSaved: true };
  }

  private buildSavedVideoCard(
    videoId: string,
    enabled: readonly Playlist[],
    watchMap: ReadonlyMap<string, VideoWatchProgress>,
  ): VideoShelfCard {
    let knownVideo: VideoItem | undefined;
    let knownPlaylist: Playlist | undefined;
    for (const playlist of enabled) {
      const match = playlist.items.find((entry) => entry.videoId === videoId);
      if (match !== undefined) {
        knownVideo = match;
        knownPlaylist = playlist;
        break;
      }
    }

    const wp = watchMap.get(videoId);
    const durationSeconds =
      wp?.durationSeconds !== undefined && wp.durationSeconds !== null && wp.durationSeconds > 0
        ? wp.durationSeconds
        : null;
    const watchedSeconds = wp !== undefined && wp.watchedSeconds > 0 ? wp.watchedSeconds : null;
    const totalMinutes =
      knownVideo !== undefined && knownVideo.minutes > 0
        ? knownVideo.minutes
        : durationSeconds !== null
          ? clampInt(Math.round(durationSeconds / 60), 1, 1_000_000)
          : null;
    const watchedMinutes =
      watchedSeconds !== null
        ? clampInt(Math.round(watchedSeconds / 60), 1, totalMinutes ?? 1_000_000)
        : null;
    const validVideoId = isYouTubeVideoId(videoId) ? videoId : null;

    return {
      id: videoId,
      kind: 'video',
      title: knownVideo?.title ?? wp?.title ?? '',
      thumbnailVideoId: validVideoId,
      openVideoId: validVideoId,
      playlistId: null,
      durationSeconds,
      watchedSeconds,
      totalMinutes,
      watchedMinutes,
      cefrLevel: knownVideo?.cefrLevel ?? knownPlaylist?.cefrLevel ?? null,
      accent: knownPlaylist?.accent ?? null,
      suggested: false,
    };
  }

  private buildSavedPlaylistCard(
    savedId: string,
    playlist: Playlist | null,
    places: PlaylistPlaceStore,
    watchMap: ReadonlyMap<string, VideoWatchProgress>,
  ): VideoShelfCard {
    if (playlist === null) {
      return {
        id: savedId,
        kind: 'playlist',
        title: '',
        thumbnailVideoId: null,
        openVideoId: null,
        playlistId: savedId,
        suggested: false,
      };
    }

    const canonicalId = playlist.youTubePlaylistId ?? playlist.id;
    const items = playlist.items;
    const placeIndex = items.length > 0 ? places.indexFor(playlist) : -1;
    const firstItem = items[0];
    const nextItem = placeIndex >= 0 ? items[placeIndex] : firstItem;
    const nextVideoId = nextItem?.videoId ?? null;
    const thumbId = firstItem?.videoId ?? null;
    const videoCount = items.length > 0 ? items.length : null;
    const totalMinutes = this.playlistTotalMinutes(items);
    const trackedWatched = items.filter((entry) => {
      const wp = watchMap.get(entry.videoId);
      return wp !== undefined && (wp.completed || wp.watchedSeconds > 0);
    }).length;
    const watchedCount = items.length === 0 || trackedWatched === 0 ? null : trackedWatched;
    const watchedSecSum = items.reduce(
      (sum, entry) => sum + (watchMap.get(entry.videoId)?.watchedSeconds ?? 0),
      0,
    );
    const watchedMinutes =
      watchedSecSum > 0
        ? clampInt(Math.round(watchedSecSum / 60), 1, totalMinutes ?? 1_000_000)
        : null;

    return {
      id: savedId,
      kind: 'playlist',
      title: playlist.title,
      thumbnailVideoId: thumbId,
      openVideoId: nextVideoId,
      playlistId: canonicalId,
      totalMinutes,
      watchedMinutes,
      videoCount,
      watchedCount,
      cefrLevel: playlist.cefrLevel,
      accent: playlist.accent,
      suggested: false,
    };
  }

  private buildSuggestedShelf(): VideoShelfData {
    let enabled = enabledPlaylists({
      all: this.playlists,
      enablePending: this.enablePending,
    });
    if (this.languageCodeFn !== undefined) {
      const code = this.safeCall(this.languageCodeFn)?.trim().toLowerCase() ?? '';
      if (code !== '') {
        enabled = enabled.filter((playlist) => playlist.language.toLowerCase() === code);
      }
    }
    const level = this.resolveLevel();
    const ranked = rankFeed(
      enabled.map((playlist) => ({ playlist })),
      level,
    );
    if (ranked.length === 0) return EMPTY_VIDEO_SHELF_DATA;
    const cards = ranked.map((entry) => this.suggestedCard(entry.playlist));
    return { cards: Object.freeze(cards), hasSaved: false };
  }

  private suggestedCard(playlist: Playlist): VideoShelfCard {
    const items = playlist.items;
    const first = items[0];
    return {
      id: playlist.id,
      kind: 'playlist',
      title: playlist.title,
      thumbnailVideoId: first?.videoId ?? null,
      openVideoId: first?.videoId ?? null,
      playlistId: playlist.youTubePlaylistId ?? playlist.id,
      totalMinutes: this.playlistTotalMinutes(items),
      videoCount: items.length,
      cefrLevel: playlist.cefrLevel,
      accent: playlist.accent,
      suggested: true,
    };
  }

  private playlistTotalMinutes(items: readonly VideoItem[]): number | null {
    const sum = items.reduce((acc, entry) => acc + (entry.minutes > 0 ? entry.minutes : 0), 0);
    return sum > 0 ? sum : null;
  }

  private resolveLevel(): string | null {
    const explicit = this.safeCall(this.learnerLevelFn)?.trim().toUpperCase() ?? '';
    if (explicit !== '' && (CEFR_LEVELS as readonly string[]).includes(explicit)) {
      return explicit;
    }
    return learnerCefrLevel(this.safeLevelResult());
  }

  private safeLevelResult(): Readonly<Record<string, unknown>> | null {
    if (this.progress === undefined) return null;
    try {
      return this.progress.levelResult;
    } catch {
      return null;
    }
  }

  private safeCall(fn: (() => string | null) | undefined): string | null {
    if (fn === undefined) return null;
    try {
      return fn();
    } catch {
      return null;
    }
  }
}

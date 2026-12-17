import type { KeyValueStore } from '@coqui/contracts';
import { isRecord } from './json-record.ts';
import { notifyVideoStoreChanged } from './video-store-changes.ts';

/**
 * Persisted watch state for one YouTube video.
 *
 * `watchedSeconds` tracks the furthest playback position reached for
 * resume/progress-bar display (separate from `PlayTimeCounter` listening
 * minutes), and `completed` marks reaching >= 90% duration or `'ended'`.
 */
export interface VideoWatchProgress {
  readonly watchedSeconds: number;
  readonly durationSeconds: number | null;
  readonly completed: boolean;
  readonly title: string | null;
}

const STORAGE_KEY = 'watch_progress';

function watchProgressEquals(
  a: VideoWatchProgress | undefined,
  b: VideoWatchProgress,
): boolean {
  return (
    a !== undefined &&
    a.watchedSeconds === b.watchedSeconds &&
    a.durationSeconds === b.durationSeconds &&
    a.completed === b.completed &&
    a.title === b.title
  );
}

function toJson(entry: VideoWatchProgress): Record<string, unknown> {
  return {
    watchedSeconds: entry.watchedSeconds,
    ...(entry.durationSeconds === null ? {} : { durationSeconds: entry.durationSeconds }),
    completed: entry.completed,
    ...(entry.title === null ? {} : { title: entry.title }),
  };
}

/** Reads and updates per-video watch progress under `'watch_progress'`. */
export class VideoWatchProgressStore {
  private readonly store: KeyValueStore;

  constructor(store: KeyValueStore) {
    this.store = store;
  }

  /**
   * Reads all stored watch progress entries, returning an empty Map on missing
   * or unreadable data.
   */
  readAll(): Map<string, VideoWatchProgress> {
    const raw = this.store.read(STORAGE_KEY);
    if (raw === null || raw === '') return new Map();
    let decoded: unknown;
    try {
      decoded = JSON.parse(raw);
    } catch {
      return new Map();
    }
    if (!isRecord(decoded)) return new Map();
    const result = new Map<string, VideoWatchProgress>();
    for (const [key, value] of Object.entries(decoded)) {
      if (key === '' || !isRecord(value)) continue;
      const rawWatched = value['watchedSeconds'];
      const watchedSeconds =
        typeof rawWatched === 'number' && Number.isFinite(rawWatched)
          ? Math.max(0, Math.trunc(rawWatched))
          : 0;
      const rawDuration = value['durationSeconds'];
      let durationSeconds: number | null = null;
      if (typeof rawDuration === 'number' && Number.isFinite(rawDuration)) {
        const parsed = Math.trunc(rawDuration);
        if (parsed > 0) durationSeconds = parsed;
      }
      const completed = value['completed'] === true;
      const rawTitle = value['title'];
      const trimmedTitle = typeof rawTitle === 'string' ? rawTitle.trim() : '';
      const title = trimmedTitle !== '' ? trimmedTitle : null;
      result.set(key, { watchedSeconds, durationSeconds, completed, title });
    }
    return result;
  }

  /** Returns the watch progress for `videoId`, or null when none is recorded. */
  read(videoId: string): VideoWatchProgress | null {
    return this.readAll().get(videoId) ?? null;
  }

  /**
   * Whether `videoId` has recorded watch progress (`completed` or positive
   * `watchedSeconds`).
   */
  isWatched(videoId: string): boolean {
    const progress = this.read(videoId);
    return progress !== null && (progress.completed || progress.watchedSeconds > 0);
  }

  /**
   * Merges and persists watch progress for `videoId`, notifying store
   * listeners only when the stored entry changes.
   */
  async record(
    videoId: string,
    options: {
      readonly watchedSeconds?: number | null | undefined;
      readonly durationSeconds?: number | null | undefined;
      readonly completed?: boolean | undefined;
      readonly title?: string | null | undefined;
    } = {},
  ): Promise<void> {
    if (videoId === '') return;
    const map = this.readAll();
    const prev = map.get(videoId);
    const nextDuration =
      options.durationSeconds !== undefined &&
      options.durationSeconds !== null &&
      options.durationSeconds > 0
        ? Math.trunc(options.durationSeconds)
        : (prev?.durationSeconds ?? null);
    const incomingWatched =
      options.watchedSeconds !== undefined &&
      options.watchedSeconds !== null &&
      options.watchedSeconds > 0
        ? Math.trunc(options.watchedSeconds)
        : 0;
    let rawWatched = Math.max(prev?.watchedSeconds ?? 0, incomingWatched);
    if (options.completed === true && nextDuration !== null && nextDuration > 0) {
      rawWatched = Math.max(rawWatched, nextDuration);
    }
    const nextWatched =
      nextDuration !== null && nextDuration > 0
        ? Math.min(Math.max(0, rawWatched), nextDuration)
        : rawWatched;
    const nextCompleted =
      (prev?.completed ?? false) ||
      options.completed === true ||
      (nextDuration !== null &&
        nextDuration > 0 &&
        nextWatched >= Math.floor(nextDuration * 0.9));
    const trimmed = options.title?.trim() ?? '';
    const nextTitle = trimmed !== '' ? trimmed : (prev?.title ?? null);
    if (nextWatched === 0 && nextDuration === null && !nextCompleted && nextTitle === null) {
      return;
    }
    const next: VideoWatchProgress = {
      watchedSeconds: nextWatched,
      durationSeconds: nextDuration,
      completed: nextCompleted,
      title: nextTitle,
    };
    if (watchProgressEquals(prev, next)) return;
    map.set(videoId, next);
    const encoded: Record<string, unknown> = {};
    for (const [k, v] of map) {
      encoded[k] = toJson(v);
    }
    await this.store.write(STORAGE_KEY, JSON.stringify(encoded));
    notifyVideoStoreChanged(this.store);
  }
}

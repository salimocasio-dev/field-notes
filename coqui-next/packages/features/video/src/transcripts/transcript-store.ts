import { deleteKey, supportsDelete, type KeyValueStore } from '@coqui/contracts';

/**
 * Keeps the raw `.srt` or `.vtt` text the learner imported, one key per
 * video (`transcript.<videoId>`). The text is parsed when it is read, so a
 * better parser later improves old tracks too.
 */
export class TranscriptStore {
  private readonly store: KeyValueStore;

  constructor(store: KeyValueStore) {
    this.store = store;
  }

  static keyFor(videoId: string): string {
    return `transcript.${videoId}`;
  }

  /** The saved text, or null when the learner has none for `videoId`. */
  read(videoId: string): string | null {
    const value = this.store.read(TranscriptStore.keyFor(videoId));
    return value === null || value.trim() === '' ? null : value;
  }

  save(videoId: string, raw: string): Promise<void> {
    return this.store.write(TranscriptStore.keyFor(videoId), raw);
  }

  /**
   * Removes the track. A store that cannot delete is given an empty text,
   * which `read` reports as none.
   */
  remove(videoId: string): Promise<void> {
    const key = TranscriptStore.keyFor(videoId);
    if (supportsDelete(this.store)) {
      return deleteKey(this.store, key);
    }
    return this.store.write(key, '');
  }
}

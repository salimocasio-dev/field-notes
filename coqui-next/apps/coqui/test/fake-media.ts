import type { MediaBlobStore, StoredMediaPack } from '../src/media/store.ts';
import type { MediaPackId } from '../src/media/pins.ts';

/** The installed packs, in memory. A write can be made to fail, and then leaves what was stored. */
export class MemoryMediaStore implements MediaBlobStore {
  readonly packs = new Map<MediaPackId, StoredMediaPack>();
  failWrites = false;

  read(id: MediaPackId): Promise<StoredMediaPack | null> {
    return Promise.resolve(this.packs.get(id) ?? null);
  }

  replace(pack: StoredMediaPack): Promise<void> {
    if (this.failWrites) return Promise.reject(new Error('the store is full'));
    this.packs.set(pack.id, pack);
    return Promise.resolve();
  }

  remove(id: MediaPackId): Promise<void> {
    this.packs.delete(id);
    return Promise.resolve();
  }
}

import type { KeyValueStore } from '@coqui/contracts';
import { isRecord } from './json-record.ts';
import { notifyVideoStoreChanged } from './video-store-changes.ts';

export const SAVED_KINDS = ['video', 'playlist'] as const;
export type SavedKind = (typeof SAVED_KINDS)[number];

export interface SavedItem {
  readonly kind: SavedKind;
  readonly id: string;
  /** Milliseconds since the epoch. */
  readonly savedAt: number;
}

const STORAGE_KEY = 'saved';

/** A JSON list under one key. Saved items ignore the registry kill switch. */
export class VideoShelf {
  private readonly store: KeyValueStore;

  constructor(store: KeyValueStore) {
    this.store = store;
  }

  read(): readonly SavedItem[] {
    const raw = this.store.read(STORAGE_KEY);
    if (raw === null) return [];
    let decoded: unknown;
    try {
      decoded = JSON.parse(raw);
    } catch {
      return [];
    }
    if (!Array.isArray(decoded)) return [];
    const items: SavedItem[] = [];
    for (const entry of decoded) {
      if (!isRecord(entry)) continue;
      const id = entry['id'];
      if (typeof id !== 'string' || id === '') continue;
      const savedAtRaw = entry['savedAt'];
      const savedAt =
        typeof savedAtRaw === 'number' && Number.isFinite(savedAtRaw)
          ? Math.trunc(savedAtRaw)
          : 0;
      items.push({
        kind: entry['kind'] === 'playlist' ? 'playlist' : 'video',
        id,
        savedAt,
      });
    }
    return items;
  }

  /** Saves once: the same kind and id again changes nothing. */
  async save(kind: SavedKind, id: string, nowMs: number): Promise<readonly SavedItem[]> {
    const items = this.read();
    if (items.some((item) => item.kind === kind && item.id === id)) return items;
    const next: SavedItem[] = [...items, { kind, id, savedAt: nowMs }];
    await this.writeAll(next);
    notifyVideoStoreChanged(this.store);
    return next;
  }

  async remove(kind: SavedKind, id: string): Promise<readonly SavedItem[]> {
    const items = this.read();
    const next = items.filter((item) => !(item.kind === kind && item.id === id));
    if (next.length === items.length) return items;
    await this.writeAll(next);
    notifyVideoStoreChanged(this.store);
    return next;
  }

  private writeAll(items: readonly SavedItem[]): Promise<void> {
    return this.store.write(
      STORAGE_KEY,
      JSON.stringify(items.map((item) => ({ kind: item.kind, id: item.id, savedAt: item.savedAt }))),
    );
  }
}

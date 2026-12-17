import {
  deleteKey,
  supportsDelete,
  type DeletableKeyValueStore,
  type KeyValueStore,
} from '@coqui/contracts';
import type { CoquiServices } from '@coqui/wiring';

export const VIDEO_STORAGE_SPACE = 'video';
export const VIDEO_STORAGE_PREFIX = 'coqui.video.';

/**
 * Wraps `store` so every key is prefixed with `prefix` (e.g. `'coqui.video.'`),
 * preserving `DeletableKeyValueStore` when the underlying store supports deletion.
 */
export function createPrefixedKeyValueStore(
  store: KeyValueStore,
  prefix = VIDEO_STORAGE_PREFIX,
): KeyValueStore {
  const base: KeyValueStore = {
    read(key: string): string | null {
      return store.read(`${prefix}${key}`);
    },
    write(key: string, value: string): Promise<void> {
      return store.write(`${prefix}${key}`, value);
    },
  };
  if (supportsDelete(store)) {
    const deletable: KeyValueStore & DeletableKeyValueStore = {
      ...base,
      delete(key: string): Promise<void> {
        return deleteKey(store, `${prefix}${key}`);
      },
    };
    return deletable;
  }
  return base;
}

const resolvedFromServices = new WeakMap<KeyValueStore, KeyValueStore>();

/**
 * Resolves the scoped `'video'` KeyValueStore: uses `explicitStore` if passed,
 * else calls `services.storageSpace('video')` when wired (M21b+), else wraps
 * `services.keyValueStore` with `'coqui.video.'` so keys match `@coqui/contracts`
 * (`VIDEO_SAVED_KEY`, `VIDEO_WATCH_PROGRESS_KEY`, `VIDEO_PLAYLIST_PLACES_KEY`,
 * `videoTranscriptKey`) without colliding with `'app'`.
 */
export function resolveVideoStorage(
  services: Pick<CoquiServices, 'keyValueStore'>,
  explicitStore?: KeyValueStore,
): KeyValueStore {
  if (explicitStore !== undefined) return explicitStore;
  const maybeStorageSpace: unknown = Reflect.get(services, 'storageSpace');
  if (typeof maybeStorageSpace === 'function') {
    const scoped: unknown = Reflect.apply(maybeStorageSpace, services, [VIDEO_STORAGE_SPACE]);
    if (
      typeof scoped === 'object' &&
      scoped !== null &&
      typeof Reflect.get(scoped, 'read') === 'function' &&
      typeof Reflect.get(scoped, 'write') === 'function'
    ) {
      return scoped as KeyValueStore;
    }
  }
  let cached = resolvedFromServices.get(services.keyValueStore);
  if (cached === undefined) {
    cached = createPrefixedKeyValueStore(services.keyValueStore, VIDEO_STORAGE_PREFIX);
    resolvedFromServices.set(services.keyValueStore, cached);
  }
  return cached;
}

// coqui_platform storage/spaces.dart, and web/web_platform.dart `_LocalStorage`.
import {
  BACKUP_KEY_PREFIX,
  type DeletableKeyValueStore,
  type KeyValueStore,
  type ListableKeyValueStore,
} from '@coqui/contracts';

// spaces.dart: StringBackend
/** Where the strings are kept. Reads are synchronous. */
export interface StringBackend {
  read(key: string): string | null;
  write(key: string, value: string): Promise<void>;
  delete(key: string): Promise<void>;
  /** Every raw key, as a new collection. Throws when it cannot list. */
  keys(): string[];
  /** Reads everything again from where it is kept, when reads are cached. */
  reload?(): Promise<void>;
}

// spaces.dart: SpaceStore
/** One space: every key read, written and deleted under `prefix`. */
export class SpaceStore implements KeyValueStore, DeletableKeyValueStore, ListableKeyValueStore {
  constructor(
    private readonly backend: StringBackend,
    readonly prefix: string,
  ) {}

  read(key: string): string | null {
    return this.backend.read(`${this.prefix}${key}`);
  }

  write(key: string, value: string): Promise<void> {
    return this.backend.write(`${this.prefix}${key}`, value);
  }

  delete(key: string): Promise<void> {
    return this.backend.delete(`${this.prefix}${key}`);
  }

  /** The keys of this space, prefix stripped. Only `coqui.` keys are ever listed. */
  keys(): string[] {
    return this.backend
      .keys()
      .filter((key) => key.startsWith(BACKUP_KEY_PREFIX) && key.startsWith(this.prefix))
      .map((key) => key.slice(this.prefix.length));
  }
}

// spaces.dart: CoquiStorage
/**
 * The app's storage, one store per space. `progress` has no prefix; `space(name)` is the
 * prefix `coqui.<name>.`. Keys are only removed by an explicit `delete`.
 */
export class CoquiStorage {
  /** The shared progress store's space. */
  readonly progress: SpaceStore;
  private readonly spaces = new Map<string, SpaceStore>();

  constructor(private readonly backend: StringBackend) {
    this.progress = new SpaceStore(backend, '');
  }

  /** A feature's own space. `name` is letters, digits, `_` or `-`. */
  space(name: string): SpaceStore {
    if (!/^[A-Za-z0-9_-]+$/.test(name)) {
      throw new TypeError(`space "${name}": a space is letters, digits, _ or -`);
    }
    let store = this.spaces.get(name);
    if (store === undefined) {
      store = new SpaceStore(this.backend, `${BACKUP_KEY_PREFIX}${name}.`);
      this.spaces.set(name, store);
    }
    return store;
  }

  /** Re-reads the backend's cache, when it has one. */
  reload(): Promise<void> {
    return this.backend.reload?.() ?? Promise.resolve();
  }
}

// web_platform.dart: _LocalStorage
class LocalStorageBackend implements StringBackend {
  constructor(private readonly injected: Storage | undefined) {}

  // Looked up at each use: reaching `localStorage` can itself throw.
  private get storage(): Storage {
    return this.injected ?? globalThis.localStorage;
  }

  read(key: string): string | null {
    try {
      return this.storage.getItem(key);
    } catch {
      return null;
    }
  }

  write(key: string, value: string): Promise<void> {
    try {
      this.storage.setItem(key, value);
    } catch {
      // As in Dart: a full or blocked storage does not fail the caller.
    }
    return Promise.resolve();
  }

  delete(key: string): Promise<void> {
    try {
      this.storage.removeItem(key);
    } catch {
      // As in Dart.
    }
    return Promise.resolve();
  }

  // No try/catch: a failed listing must not look like an empty one.
  keys(): string[] {
    const storage = this.storage;
    const out: string[] = [];
    for (let i = 0; i < storage.length; i++) {
      const key = storage.key(i);
      if (key !== null) out.push(key);
    }
    return out;
  }
}

// web_platform.dart: openStorage
/** The browser's localStorage, read and written directly with the raw `coqui.*` keys. */
export function openWebStorage(storage?: Storage): CoquiStorage {
  return new CoquiStorage(new LocalStorageBackend(storage));
}

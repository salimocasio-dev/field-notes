// coqui_platform storage/spaces.dart, and web/web_platform.dart `_LocalStorage`.
import {
  BACKUP_KEY_PREFIX,
  type DeletableKeyValueStore,
  type KeyValueStore,
  type ListableKeyValueStore,
} from '@coqui/contracts';
import { recoveryProgress, resumeWrites, suspendWrites } from './write-gate';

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
  /** Resolves once the earlier writes and deletes are on disk, as far as the system can say. */
  flush?(): Promise<void>;
  /** Every stored key, also those `keys` cannot read, when the two differ. */
  rawKeys?(): string[] | Promise<string[]>;
}

// spaces.dart: SpaceStore
/** One space: every key read, written and deleted under `prefix`. */
export class SpaceStore implements KeyValueStore, DeletableKeyValueStore, ListableKeyValueStore {
  constructor(
    private readonly backend: StringBackend,
    readonly prefix: string,
    /** Why writes are refused right now, or null. */
    private readonly refusal: () => string | null = () => null,
  ) {}

  private change(action: () => Promise<void>): Promise<void> {
    const reason = this.refusal();
    return reason === null ? action() : Promise.reject(new Error(`writes are suspended: ${reason}`));
  }

  read(key: string): string | null {
    return this.backend.read(`${this.prefix}${key}`);
  }

  write(key: string, value: string): Promise<void> {
    return this.change(() => this.backend.write(`${this.prefix}${key}`, value));
  }

  delete(key: string): Promise<void> {
    return this.change(() => this.backend.delete(`${this.prefix}${key}`));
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
 * prefix `coqui.<name>.`. Keys are only removed by an explicit `delete`. While a restore is
 * running or waiting to be recovered, every `write` and `delete` rejects.
 */
export class CoquiStorage {
  /** The shared progress store's space. */
  readonly progress: SpaceStore;
  /** `progress`, but never refused: for `ProgressStorage` only. */
  readonly [recoveryProgress]: SpaceStore;
  private readonly spaces = new Map<string, SpaceStore>();
  private suspended: string | null = null;
  private readonly refusal = (): string | null => this.suspended;

  constructor(private readonly backend: StringBackend) {
    this.progress = new SpaceStore(backend, '', this.refusal);
    this[recoveryProgress] = new SpaceStore(backend, '');
  }

  [suspendWrites](reason: string): void {
    this.suspended = reason;
  }

  [resumeWrites](): void {
    this.suspended = null;
  }

  /** A feature's own space. `name` is letters, digits, `_` or `-`. */
  space(name: string): SpaceStore {
    if (!/^[A-Za-z0-9_-]+$/.test(name)) {
      throw new TypeError(`space "${name}": a space is letters, digits, _ or -`);
    }
    let store = this.spaces.get(name);
    if (store === undefined) {
      store = new SpaceStore(this.backend, `${BACKUP_KEY_PREFIX}${name}.`, this.refusal);
      this.spaces.set(name, store);
    }
    return store;
  }

  /** Re-reads the backend's cache, when it has one. */
  reload(): Promise<void> {
    return this.backend.reload?.() ?? Promise.resolve();
  }

  /** Waits until the earlier writes and deletes are on disk, when the backend can tell. */
  flush(): Promise<void> {
    return this.backend.flush?.() ?? Promise.resolve();
  }

  /** Every stored `coqui.` key, also those that cannot be read as text. For start over. */
  async rawKeys(): Promise<string[]> {
    const keys = await (this.backend.rawKeys?.() ?? this.backend.keys());
    return keys.filter((key) => key.startsWith(BACKUP_KEY_PREFIX));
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

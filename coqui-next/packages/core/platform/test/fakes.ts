// Hand-written fakes of the browser objects and native plugins the package uses.
import type { NativeStoragePlugin } from '../src/index';

export class FakeStorage implements Storage {
  readonly data = new Map<string, string>();
  constructor(initial: Readonly<Record<string, string>> = {}) {
    for (const [key, value] of Object.entries(initial)) this.data.set(key, value);
  }
  get length(): number {
    return this.data.size;
  }
  clear(): void {
    this.data.clear();
  }
  getItem(key: string): string | null {
    return this.data.get(key) ?? null;
  }
  key(index: number): string | null {
    return [...this.data.keys()][index] ?? null;
  }
  removeItem(key: string): void {
    this.data.delete(key);
  }
  setItem(key: string, value: string): void {
    this.data.set(key, value);
  }
}

export function pluginError(code: string, message = code, data?: unknown): Error {
  return Object.assign(new Error(message), { code, data });
}

/** A half-written book or journal, as `AtomicFiles` names it. */
const STAGING = /^[0-9a-f]+\.book\.[0-9]+-[0-9]+\.tmp$/;
const JOURNAL_STAGING = /^coqui_restore_journal\.json\.[0-9]+-[0-9]+\.tmp$/;

/** An exclusive lock several instances can share, as the Web Lock is shared by a whole origin. */
export function fakeLock(): <T>(work: () => Promise<T>) => Promise<T> {
  let tail: Promise<unknown> = Promise.resolve();
  return <T>(work: () => Promise<T>): Promise<T> => {
    const run = tail.then(work);
    tail = run.catch(() => undefined);
    return run;
  };
}

/** The `CoquiStorage` plugin over maps. `fail` makes matching calls reject. */
export class FakeNativeStorage implements NativeStoragePlugin {
  readonly prefs = new Map<string, string>();
  /** Preferences `prefsGetAll` leaves out: not text, or text with a reserved prefix. */
  readonly otherPrefs = new Map<string, unknown>();
  readonly files = new Map<string, string>();
  /** Files in the support folder beside `coqui_restore_journal.json`. */
  readonly supportFiles = new Map<string, string>();
  journal: string | null = null;
  readonly calls: string[] = [];
  fail: (call: string) => Error | null = () => null;

  private run<T>(call: string, action: () => T): Promise<T> {
    this.calls.push(call);
    const error = this.fail(call);
    if (error !== null) return Promise.reject(error);
    try {
      return Promise.resolve(action());
    } catch (thrown) {
      return Promise.reject(thrown instanceof Error ? thrown : new Error(String(thrown)));
    }
  }

  prefsGetAll(): Promise<{ entries: Record<string, string> }> {
    return this.run('prefsGetAll', () => ({ entries: Object.fromEntries(this.prefs) }));
  }
  prefsSet({ key, value }: { key: string; value: string }): Promise<void> {
    return this.run(`prefsSet ${key}`, () => {
      this.prefs.set(key, value);
    });
  }
  prefsRemove({ key }: { key: string }): Promise<void> {
    return this.run(`prefsRemove ${key}`, () => {
      this.prefs.delete(key);
      this.otherPrefs.delete(key);
    });
  }
  prefsKeys(): Promise<{ keys: string[] }> {
    return this.run('prefsKeys', () => ({
      keys: [...this.prefs.keys(), ...this.otherPrefs.keys()].filter((key) =>
        key.startsWith('coqui.'),
      ),
    }));
  }
  prefsFlush(): Promise<void> {
    return this.run('prefsFlush', () => undefined);
  }
  booksWrite({ fileName, content }: { fileName: string; content: string }): Promise<void> {
    return this.run(`booksWrite ${fileName}`, () => {
      this.files.set(fileName, content);
    });
  }
  booksRead({ fileName }: { fileName: string }): Promise<{ content?: string | null }> {
    return this.run(`booksRead ${fileName}`, () => {
      const content = this.files.get(fileName);
      return content === undefined ? {} : { content };
    });
  }
  booksDelete({ fileName }: { fileName: string }): Promise<void> {
    return this.run(`booksDelete ${fileName}`, () => {
      this.files.delete(fileName);
    });
  }
  booksList(): Promise<{ fileNames: string[]; stagingNames: string[] }> {
    return this.run('booksList', () => ({
      fileNames: [...this.files.keys()],
      stagingNames: [...this.files.keys()].filter((name) => STAGING.test(name)),
    }));
  }
  booksDeleteStaging({ fileName }: { fileName: string }): Promise<void> {
    return this.run(`booksDeleteStaging ${fileName}`, () => {
      if (!STAGING.test(fileName)) throw new Error('not a staging file name');
      this.files.delete(fileName);
    });
  }
  journalRead(): Promise<{ text?: string | null }> {
    return this.run('journalRead', () => ({ text: this.journal }));
  }
  journalWrite({ text }: { text: string }): Promise<void> {
    return this.run('journalWrite', () => {
      this.journal = text;
    });
  }
  journalClear(): Promise<void> {
    return this.run('journalClear', () => {
      let failure = this.fail('journalListStaging');
      if (failure === null) {
        for (const name of [...this.supportFiles.keys()]) {
          if (!JOURNAL_STAGING.test(name)) continue;
          const error = this.fail(`journalDeleteStaging ${name}`);
          if (error !== null) {
            failure ??= error;
          } else {
            this.supportFiles.delete(name);
          }
        }
      }
      const finalError = this.fail('journalDeleteFinal');
      if (finalError !== null) {
        failure ??= finalError;
      } else {
        this.journal = null;
      }
      if (failure !== null) throw failure;
    });
  }
  journalStagingNames(): Promise<{ names: string[] }> {
    return this.run('journalStagingNames', () => {
      const listingError = this.fail('journalListStaging');
      if (listingError !== null) throw listingError;
      return {
        names: [...this.supportFiles.keys()].filter((name) => JOURNAL_STAGING.test(name)),
      };
    });
  }
}

interface Handlers {
  onsuccess?: () => void;
  onerror?: () => void;
  onupgradeneeded?: () => void;
  onblocked?: () => void;
}

interface FakeRequest extends Handlers {
  result?: unknown;
  error?: { name: string; message: string } | null;
}

/** The IndexedDB surface the package uses; writes apply only when the transaction commits. */
export class FakeIdb {
  readonly databases = new Map<string, Map<string, Map<string, unknown>>>();
  readonly versions = new Map<string, number>();
  opens = 0;
  /** A DOMException name the next write's transaction aborts with. */
  abortNextWrite: string | null = null;

  get factory(): IDBFactory {
    return { open: (name: string, version: number) => this.open(name, version) } as unknown as IDBFactory;
  }

  store(database: string, store: string): Map<string, unknown> {
    const found = this.databases.get(database)?.get(store);
    if (found === undefined) throw new Error(`no store ${database}/${store}`);
    return found;
  }

  private open(name: string, version: number): FakeRequest {
    this.opens++;
    const request: FakeRequest = {};
    queueMicrotask(() => {
      let stores = this.databases.get(name);
      const upgrade = stores === undefined;
      stores ??= new Map();
      this.databases.set(name, stores);
      this.versions.set(name, version);
      request.result = this.connection(stores);
      if (upgrade) request.onupgradeneeded?.();
      request.onsuccess?.();
    });
    return request;
  }

  private connection(stores: Map<string, Map<string, unknown>>): unknown {
    return {
      objectStoreNames: { contains: (store: string) => stores.has(store) },
      createObjectStore: (store: string) => {
        stores.set(store, new Map());
      },
      close: () => undefined,
      transaction: (store: string) => this.transaction(stores, store),
    };
  }

  private transaction(stores: Map<string, Map<string, unknown>>, name: string): unknown {
    const records = stores.get(name);
    if (records === undefined) throw new Error(`NotFoundError: ${name}`);
    const transaction: {
      oncomplete?: () => void;
      onerror?: () => void;
      onabort?: () => void;
      error: { name: string; message: string } | null;
      objectStore: () => unknown;
    } = { error: null, objectStore: () => objectStore };
    const request = (result: () => unknown, write?: () => void): FakeRequest => {
      const made: FakeRequest = {};
      queueMicrotask(() => {
        if (write !== undefined && this.abortNextWrite !== null) {
          transaction.error = { name: this.abortNextWrite, message: 'aborted' };
          this.abortNextWrite = null;
          transaction.onabort?.();
          return;
        }
        write?.();
        made.result = result();
        transaction.oncomplete?.();
      });
      return made;
    };
    const objectStore = {
      put: (value: unknown, key: string) =>
        request(
          () => key,
          () => records.set(key, value),
        ),
      get: (key: string) => request(() => records.get(key)),
      delete: (key: string) =>
        request(
          () => undefined,
          () => records.delete(key),
        ),
      getAllKeys: () => request(() => [...records.keys()].sort()),
    };
    return transaction;
  }
}

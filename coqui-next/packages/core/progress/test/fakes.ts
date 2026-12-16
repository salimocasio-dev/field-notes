import {
  BookStorageFullError,
  type BookFileStore,
  type Clock,
  type DeletableKeyValueStore,
  type KeyValueStore,
  type Language,
  type ListableBookFileStore,
  type ListableKeyValueStore,
  SPANISH,
} from '@coqui/contracts';
import { AppProgressBackup, type AppProgressBackupOptions } from '../src/index';

export const FIXTURE_START = 1795176000000;
export const DAY = 86_400_000;

export class FakeClock implements Clock {
  constructor(public now = FIXTURE_START) {}
  nowMs(): number {
    return this.now;
  }
}

export class Keys implements KeyValueStore, ListableKeyValueStore, DeletableKeyValueStore {
  readonly values: Map<string, string>;
  readonly writes: string[] = [];
  failWriteOnceOn: string | undefined;
  skipWriteOnceOn: string | undefined;

  constructor(initial: Readonly<Record<string, string>> = {}) {
    this.values = new Map(Object.entries(initial));
  }

  read(key: string): string | null {
    return this.values.get(key) ?? null;
  }

  write(key: string, value: string): Promise<void> {
    this.writes.push(key);
    if (key === this.failWriteOnceOn) {
      this.failWriteOnceOn = undefined;
      return Promise.reject(new Error(`failed writing ${key}`));
    }
    if (key === this.skipWriteOnceOn) this.skipWriteOnceOn = undefined;
    else this.values.set(key, value);
    return Promise.resolve();
  }

  delete(key: string): Promise<void> {
    this.values.delete(key);
    return Promise.resolve();
  }

  keys(): readonly string[] {
    return [...this.values.keys()];
  }
}

export class Books implements BookFileStore, ListableBookFileStore {
  readonly values: Map<string, string>;
  readonly writes: string[] = [];
  failOnceOn: string | undefined;

  constructor(initial: Readonly<Record<string, string>> = {}) {
    this.values = new Map(Object.entries(initial));
  }

  bookIds(): Promise<readonly string[]> {
    return Promise.resolve([...this.values.keys()]);
  }

  readBook(id: string): Promise<string | null> {
    return Promise.resolve(this.values.get(id) ?? null);
  }

  writeBook(id: string, content: string): Promise<void> {
    this.writes.push(id);
    if (id === this.failOnceOn) {
      this.failOnceOn = undefined;
      return Promise.reject(new BookStorageFullError(id, 'injected one-shot failure'));
    }
    this.values.set(id, content);
    return Promise.resolve();
  }

  deleteBook(id: string): Promise<void> {
    this.values.delete(id);
    return Promise.resolve();
  }
}

export const fixtureLanguage = (code: string): Language => ({ ...SPANISH, code });

export function backup(options: Partial<AppProgressBackupOptions> = {}): AppProgressBackup {
  return new AppProgressBackup({
    keys: new Keys(),
    books: new Books(),
    clock: new FakeClock(),
    build: 'test',
    flush: () => Promise.resolve(),
    onRestored: () => {},
    onErased: () => {},
    ...options,
  });
}

export function snapshot(keys: Keys, books: Books) {
  return { keys: Object.fromEntries(keys.values), books: Object.fromEntries(books.values) };
}

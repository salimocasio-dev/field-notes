import assert from 'node:assert/strict';
import {
  BookStorageFullError,
  type BookFileStore,
  type ListableBookFileStore,
} from '@coqui/contracts';
import { FakeClock, FakeKeyValueStore } from '@coqui/testing';
import { AppProgressBackup } from '@coqui/progress';

type Records = Readonly<Record<string, string>>;

export interface BackupRecords {
  readonly keys: Records;
  readonly books: Records;
}

class Keys extends FakeKeyValueStore {
  private readonly names: Set<string>;

  constructor(initial: Records) {
    super(Object.entries(initial));
    this.names = new Set(Object.keys(initial));
  }

  keys(): Iterable<string> {
    return this.names;
  }

  override async write(key: string, value: string): Promise<void> {
    await super.write(key, value);
    this.names.add(key);
  }

  override async delete(key: string): Promise<void> {
    await super.delete(key);
    this.names.delete(key);
  }

  snapshot(): Records {
    return Object.fromEntries([...this.names].map((key) => {
      const value = this.read(key);
      assert(value !== null, key);
      return [key, value];
    }));
  }
}

class Books implements BookFileStore, ListableBookFileStore {
  readonly values: Map<string, string>;
  readonly writes: string[] = [];
  failOnceOn: string | undefined;

  constructor(initial: Records) {
    this.values = new Map(Object.entries(initial));
  }

  bookIds(): Promise<string[]> {
    return Promise.resolve([...this.values.keys()]);
  }

  readBook(id: string): Promise<string | null> {
    return Promise.resolve(this.values.get(id) ?? null);
  }

  async writeBook(id: string, body: string): Promise<void> {
    this.writes.push(id);
    if (id === this.failOnceOn) {
      this.failOnceOn = undefined;
      throw new BookStorageFullError(id, 'injected write failure');
    }
    this.values.set(id, body);
    await Promise.resolve();
  }

  deleteBook(id: string): Promise<void> {
    this.values.delete(id);
    return Promise.resolve();
  }
}

export function backupHarness(initial: BackupRecords, time: number) {
  const keys = new Keys(initial.keys);
  const books = new Books(initial.books);
  const callbacks: string[] = [];
  const snapshot = (): BackupRecords => ({ keys: keys.snapshot(), books: Object.fromEntries(books.values) });
  const backup = new AppProgressBackup({
    keys,
    books,
    clock: new FakeClock(time),
    build: 'acceptance-ts',
    flush: () => { callbacks.push('flush'); return Promise.resolve(); },
    onRestored: () => { callbacks.push('restored'); },
    onErased: () => { callbacks.push('erased'); },
  });
  return { keys, books, backup, snapshot, callbacks };
}

export function recordsOf(file: string): BackupRecords {
  const { keys, books } = JSON.parse(file) as BackupRecords;
  return { keys, books };
}

// app/lib/src/progress_backup.dart `restore` and `eraseAll`, made crash-safe: a restore is
// written down in a journal first and is committed only when that journal is cleared.
import {
  BACKUP_KEY_PREFIX,
  isBackupKey,
  LEGACY_PALABRAS_KEY,
  type BookFileStore,
  type ListableBookFileStore,
} from '@coqui/contracts';
import { checkBookId } from './book-ids';
import type { RestoreJournal } from './restore-journal';
import { serialQueue } from './serial';
import type { CoquiStorage } from './storage';

/** The learner's progress: backup keys with their text, and book bodies by id. */
export interface StorageSnapshot {
  readonly keys: Readonly<Record<string, string>>;
  readonly books: Readonly<Record<string, string>>;
}

/** A restore did not happen. `rolledBack` is false when the earlier progress is not verified back. */
export class RestoreFailedError extends Error {
  override readonly name = 'RestoreFailedError';

  constructor(
    readonly rolledBack: boolean,
    /** For logs; never shown to the learner. */
    readonly detail: string | null = null,
  ) {
    super(
      `restore failed (${rolledBack ? 'earlier progress kept' : 'earlier progress NOT verified'})` +
        (detail === null ? '' : `: ${detail}`),
    );
  }
}

/** Start over left something behind. */
export class ErasureIncompleteError extends Error {
  override readonly name = 'ErasureIncompleteError';

  constructor(
    readonly remainingKeys: readonly string[],
    readonly remainingBooks: readonly string[],
  ) {
    super(
      `erasure incomplete: ${String(remainingKeys.length)} keys and ` +
        `${String(remainingBooks.length)} books remain`,
    );
  }
}

interface JournalRecord {
  readonly version: 1;
  readonly previous: StorageSnapshot;
  readonly target: { readonly keys: readonly string[]; readonly books: readonly string[] };
}

export interface ProgressStorageOptions {
  storage: CoquiStorage;
  books: BookFileStore & ListableBookFileStore;
  journal: RestoreJournal;
}

const isKeptKey = (key: string): boolean => isBackupKey(key) || key === LEGACY_PALABRAS_KEY;

function sameMembers(a: readonly string[], b: readonly string[]): boolean {
  const set = new Set(a);
  return a.length === b.length && b.every((item) => set.has(item));
}

async function quietly(action: () => Promise<void>): Promise<void> {
  try {
    await action();
  } catch {
    // Best effort: the rest still runs, and the result is verified afterwards.
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isBookId(id: string): boolean {
  try {
    checkBookId(id);
    return true;
  } catch {
    return false;
  }
}

function isStringMap(
  value: unknown,
  accepts: (key: string) => boolean,
): value is Record<string, string> {
  return (
    isRecord(value) &&
    Object.entries(value).every(([key, entry]) => accepts(key) && typeof entry === 'string')
  );
}

function isNameList(value: unknown, accepts: (name: string) => boolean): value is string[] {
  return (
    Array.isArray(value) && value.every((name) => typeof name === 'string' && accepts(name))
  );
}

// Anything that could make a rollback touch a key or id a restore never writes is refused.
function parseJournal(text: string): JournalRecord | null {
  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch {
    return null;
  }
  if (!isRecord(json) || json['version'] !== 1) return null;
  const previous = json['previous'];
  const target = json['target'];
  if (!isRecord(previous) || !isRecord(target)) return null;
  const { keys, books } = previous;
  const targetKeys = target['keys'];
  const targetBooks = target['books'];
  if (!isStringMap(keys, isKeptKey) || !isStringMap(books, isBookId)) return null;
  if (!isNameList(targetKeys, isBackupKey) || !isNameList(targetBooks, isBookId)) return null;
  return { version: 1, previous: { keys, books }, target: { keys: targetKeys, books: targetBooks } };
}

export class ProgressStorage {
  private readonly storage: CoquiStorage;
  private readonly books: BookFileStore & ListableBookFileStore;
  private readonly journal: RestoreJournal;
  // Snapshot, restore, recovery and erasure never interleave.
  private readonly queue = serialQueue();

  constructor(options: ProgressStorageOptions) {
    this.storage = options.storage;
    this.books = options.books;
    this.journal = options.journal;
  }

  /** Everything that goes into a backup. Rejects rather than leave something out. */
  snapshot(): Promise<StorageSnapshot> {
    return this.queue(() => this.capture(isBackupKey));
  }

  /** Replaces all progress with `next`, all or nothing. */
  replaceAll(next: StorageSnapshot): Promise<void> {
    return this.queue(() => this.replace(next));
  }

  /** Undoes a restore that was interrupted. Call at start, before using the progress. */
  recover(): Promise<'none' | 'rolledBack'> {
    return this.queue(() => this.recoverNow());
  }

  /** Deletes every `coqui.` key and every book. Never resolves on a partial deletion. */
  eraseAll(): Promise<void> {
    return this.queue(() => this.erase());
  }

  private backupKeys(accepts: (key: string) => boolean): string[] {
    return this.storage.progress.keys().filter(accepts);
  }

  private async capture(accepts: (key: string) => boolean): Promise<StorageSnapshot> {
    const keys: [string, string][] = [];
    for (const key of this.backupKeys(accepts)) {
      const value = this.storage.progress.read(key);
      if (value === null) throw new Error(`Key ${key} is listed but has no value.`);
      keys.push([key, value]);
    }
    const books: [string, string][] = [];
    for (const id of await this.books.bookIds()) {
      const body = await this.books.readBook(id);
      if (body === null) throw new Error(`Book ${id} is listed but has no body.`);
      books.push([id, body]);
    }
    return { keys: Object.fromEntries(keys), books: Object.fromEntries(books) };
  }

  private async replace(next: StorageSnapshot): Promise<void> {
    // (a) Nothing is touched unless the whole input is acceptable.
    const keys = Object.entries(next.keys);
    const books = Object.entries(next.books);
    for (const [key, value] of keys) {
      if (!isBackupKey(key)) throw new TypeError(`key "${key}" never goes into a backup`);
      if (typeof value !== 'string') throw new TypeError(`value of "${key}" is not text`);
    }
    for (const [id, body] of books) {
      checkBookId(id);
      if (typeof body !== 'string') throw new TypeError(`body of book "${id}" is not text`);
    }

    // (b) An earlier interrupted restore is undone first.
    await this.recoverNow();

    // (c) Keep what is there now.
    let previous: StorageSnapshot;
    try {
      previous = await this.capture(isKeptKey);
    } catch (error) {
      throw new RestoreFailedError(true, `could not keep the current progress: ${String(error)}`);
    }

    // (d) Write it down before touching anything.
    const record: JournalRecord = {
      version: 1,
      previous,
      target: { keys: keys.map(([key]) => key), books: books.map(([id]) => id) },
    };
    const text = JSON.stringify(record);
    try {
      await this.journal.write(text);
      if ((await this.journal.read()) !== text) {
        throw new Error('the journal did not read back as written');
      }
    } catch (error) {
      await quietly(() => this.journal.clear());
      throw new RestoreFailedError(true, `could not write the restore journal: ${String(error)}`);
    }

    try {
      // (e) Delete, then write and read back.
      for (const key of Object.keys(previous.keys)) await this.storage.progress.delete(key);
      for (const id of Object.keys(previous.books)) await this.books.deleteBook(id);
      for (const [key, value] of keys) {
        await this.storage.progress.write(key, value);
        if (this.storage.progress.read(key) !== value) {
          throw new Error(`${key} did not read back as written`);
        }
      }
      for (const [id, body] of books) {
        await this.books.writeBook(id, body);
        if ((await this.books.readBook(id)) !== body) {
          throw new Error(`book ${id} did not read back as written`);
        }
      }
      // (f) Exactly the new progress is there.
      await this.storage.reload();
      if (
        !sameMembers(this.backupKeys(isBackupKey), record.target.keys) ||
        keys.some(([key, value]) => this.storage.progress.read(key) !== value) ||
        !sameMembers(await this.books.bookIds(), record.target.books)
      ) {
        throw new Error('the stored progress is not the restored one');
      }
      // (g) Clearing the journal commits the restore.
      await this.journal.clear();
    } catch (error) {
      if (!(await this.rollBack(record))) {
        throw new RestoreFailedError(false, String(error));
      }
      await quietly(() => this.journal.clear());
      throw new RestoreFailedError(true, String(error));
    }
  }

  private async recoverNow(): Promise<'none' | 'rolledBack'> {
    let text: string | null;
    try {
      text = await this.journal.read();
    } catch (error) {
      throw new RestoreFailedError(false, `the restore journal cannot be read: ${String(error)}`);
    }
    if (text === null) return 'none';
    const record = parseJournal(text);
    if (record === null) throw new RestoreFailedError(false, 'the restore journal is damaged');
    if (!(await this.rollBack(record))) {
      throw new RestoreFailedError(false, 'the interrupted restore could not be undone');
    }
    try {
      await this.journal.clear();
    } catch (error) {
      throw new RestoreFailedError(true, `the journal could not be cleared: ${String(error)}`);
    }
    return 'rolledBack';
  }

  /** Puts `previous` back and says whether that was verified. */
  private async rollBack(record: JournalRecord): Promise<boolean> {
    const { previous, target } = record;
    for (const key of target.keys) await quietly(() => this.storage.progress.delete(key));
    for (const id of target.books) await quietly(() => this.books.deleteBook(id));
    for (const [key, value] of Object.entries(previous.keys)) {
      await quietly(() => this.storage.progress.write(key, value));
    }
    for (const [id, body] of Object.entries(previous.books)) {
      await quietly(() => this.books.writeBook(id, body));
    }
    try {
      await this.storage.reload();
      const listedKeys = new Set(this.storage.progress.keys());
      const listedBooks = new Set(await this.books.bookIds());
      for (const [key, value] of Object.entries(previous.keys)) {
        if (this.storage.progress.read(key) !== value) return false;
      }
      for (const [id, body] of Object.entries(previous.books)) {
        if (!listedBooks.has(id) || (await this.books.readBook(id)) !== body) return false;
      }
      // Nothing of the abandoned restore is left.
      return (
        target.keys.every((key) => Object.hasOwn(previous.keys, key) || !listedKeys.has(key)) &&
        target.books.every((id) => Object.hasOwn(previous.books, id) || !listedBooks.has(id))
      );
    } catch {
      return false;
    }
  }

  private async erase(): Promise<void> {
    for (const key of this.backupKeys((k) => k.startsWith(BACKUP_KEY_PREFIX))) {
      await quietly(() => this.storage.progress.delete(key));
    }
    let ids: readonly string[] = [];
    try {
      ids = await this.books.bookIds();
    } catch {
      // The listing below must succeed for the erasure to resolve.
    }
    for (const id of ids) await quietly(() => this.books.deleteBook(id));
    await this.storage.reload();
    const remainingKeys = this.backupKeys((k) => k.startsWith(BACKUP_KEY_PREFIX));
    const remainingBooks = await this.books.bookIds();
    if (remainingKeys.length > 0 || remainingBooks.length > 0) {
      throw new ErasureIncompleteError(remainingKeys, remainingBooks);
    }
    await this.journal.clear();
  }
}

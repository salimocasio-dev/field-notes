// app/lib/src/progress_backup.dart `restore` and `eraseAll`, made crash-safe: a restore is
// written down in a journal first and is committed only when that journal is cleared.
import {
  BACKUP_KEY_PREFIX,
  isBackupKey,
  LEGACY_PALABRAS_KEY,
  type BookFileStore,
  type ListableBookFileStore,
} from '@coqui/contracts';
import type { BackupStaging } from './backup-file-saver';
import { checkBookId } from './book-ids';
import type { StagingBookFileStore } from './native-book-store';
import { isNativeHost } from './native-host';
import type { RestoreJournal } from './restore-journal';
import { serialQueue } from './serial';
import type { CoquiStorage } from './storage';
import {
  type BookWrites,
  isGatedBooks,
  recoveryBooks,
  recoveryProgress,
  resumeWrites,
  suspendWrites,
} from './write-gate';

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

/** Runs `work` while nothing else holding the same lock runs, and settles with its result. */
export type StorageLock = <T>(work: () => Promise<T>) => Promise<T>;

export interface ProgressStorageOptions {
  storage: CoquiStorage;
  /**
   * The same store instance the app writes books with. Only the stores of this package can
   * refuse those writes during a restore.
   */
  books: BookFileStore & ListableBookFileStore & StagingBookFileStore;
  journal: RestoreJournal;
  /**
   * The default is one exclusive Web Lock for the whole origin, because every tab shares the
   * journal. Without Web Locks, the phone app queues every instance in its one page, and a
   * browser does not restore, recover or start over.
   */
  lock?: StorageLock;
  /** The backup saver on a phone, so start over also removes what it staged. */
  backupStaging?: BackupStaging;
  /** For tests. */
  isNativeHost?: () => boolean;
}

const LOCK_NAME = 'coqui.progress-storage';
const NO_LOCK = 'no exclusive lock';

// One per page: every instance without a better lock takes its turn here.
const pageQueue: StorageLock = serialQueue();

/** The lock, and whether it keeps every other holder of the same stores out. */
function chooseLock(options: ProgressStorageOptions): { lock: StorageLock; exclusive: boolean } {
  if (options.lock !== undefined) return { lock: options.lock, exclusive: true };
  const locks = (globalThis as { navigator?: { locks?: LockManager } }).navigator?.locks;
  if (locks === undefined) {
    // A phone app is one WebView with one page; a browser can have another tab open.
    return { lock: pageQueue, exclusive: (options.isNativeHost ?? isNativeHost)() };
  }
  // The lock is held until the promise `work` returns settles.
  const lock = <T>(work: () => Promise<T>): Promise<T> =>
    locks.request(LOCK_NAME, { mode: 'exclusive' }, () => work());
  return { lock, exclusive: true };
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

/**
 * A journal that may hold a record can be replayed over whatever is there when it is, so writes
 * to `storage` are refused from before the journal is written until it is confirmed gone.
 */
export class ProgressStorage {
  private readonly storage: CoquiStorage;
  private readonly books: ProgressStorageOptions['books'];
  private readonly journal: RestoreJournal;
  private readonly backupStaging: BackupStaging | undefined;
  // Snapshot, restore, recovery and erasure never interleave.
  private readonly lock: StorageLock;
  // False in a browser without Web Locks: nothing that writes the journal or replays it runs.
  private readonly exclusive: boolean;

  constructor(options: ProgressStorageOptions) {
    this.storage = options.storage;
    this.books = options.books;
    this.journal = options.journal;
    this.backupStaging = options.backupStaging;
    const { lock, exclusive } = chooseLock(options);
    this.lock = lock;
    this.exclusive = exclusive;
  }

  /**
   * Everything that goes into a backup. Rejects rather than leave something out, and while a
   * restore journal exists (or cannot be read), since the progress may be a half-made replacement.
   */
  snapshot(): Promise<StorageSnapshot> {
    return this.lock(async () => {
      await this.storage.reload();
      await this.refuseWhileJournaled();
      return this.capture(isBackupKey);
    });
  }

  /** Replaces all progress with `next`, all or nothing. */
  replaceAll(next: StorageSnapshot): Promise<void> {
    return this.lock(() => this.replace(next));
  }

  /**
   * Undoes a restore that was interrupted. Call at start, before using the progress. When it
   * rejects, writes stay refused until it succeeds (or `eraseAll` does).
   */
  recover(): Promise<'none' | 'rolledBack'> {
    return this.lock(() => this.recoverNow());
  }

  /** Deletes every `coqui.` key and every book. Never resolves on a partial deletion. */
  eraseAll(): Promise<void> {
    return this.lock(() => this.erase());
  }

  private backupKeys(accepts: (key: string) => boolean): string[] {
    return this.storage.progress.keys().filter(accepts);
  }

  private requireExclusive(): void {
    if (!this.exclusive) throw new RestoreFailedError(true, NO_LOCK);
  }

  // Keys and books are refused and allowed together.
  private suspend(): void {
    const reason = 'a restore is running or waiting to be recovered';
    this.storage[suspendWrites](reason);
    if (isGatedBooks(this.books)) this.books[suspendWrites](reason);
  }

  private resume(): void {
    this.storage[resumeWrites]();
    if (isGatedBooks(this.books)) this.books[resumeWrites]();
  }

  /** What a restore, rollback or erasure writes books through. A foreign store has no gate. */
  private get bookWrites(): BookWrites {
    return isGatedBooks(this.books) ? this.books[recoveryBooks] : this.books;
  }

  private async refuseWhileJournaled(): Promise<void> {
    let record: string | null;
    try {
      record = await this.journal.read();
    } catch {
      throw new RestoreFailedError(false, 'the restore journal could not be read');
    }
    if (record !== null) {
      throw new RestoreFailedError(false, 'a restore is waiting to be recovered');
    }
  }

  private async journalIsGone(): Promise<boolean> {
    try {
      return (await this.journal.read()) === null;
    } catch {
      return false;
    }
  }

  private async clearJournal(): Promise<boolean> {
    await quietly(() => this.journal.clear());
    return this.journalIsGone();
  }

  /**
   * Commits by clearing the journal, then reads it once. False: the record is still there.
   * Throws when that cannot be told: changing anything then would have no record.
   */
  private async clearToCommit(): Promise<boolean> {
    await quietly(() => this.journal.clear());
    try {
      return (await this.journal.read()) === null;
    } catch {
      throw new RestoreFailedError(false, 'commit not confirmed');
    }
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
    this.requireExclusive();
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
    // Writes come back only where the journal is confirmed gone; anything else waits for
    // `recover`.
    this.suspend();
    await this.commit(keys, books);
  }

  /** The progress a rollback would put back. Refuses what it could not put back. */
  private async keepCurrent(targetKeys: readonly string[]): Promise<StorageSnapshot> {
    let previous: StorageSnapshot;
    let stored: ReadonlySet<string>;
    try {
      // Also waits for the writes that were under way before they were refused.
      await this.storage.reload();
      previous = await this.capture(isKeptKey);
      stored = new Set(await this.storage.rawKeys());
    } catch (error) {
      throw new RestoreFailedError(true, `could not keep the current progress: ${String(error)}`);
    }
    // There but not captured: not readable as text, so writing over it could not be undone.
    const unreadable = targetKeys.filter(
      (key) => stored.has(key) && !Object.hasOwn(previous.keys, key),
    );
    if (unreadable.length > 0) {
      throw new RestoreFailedError(true, `stored values are not text: ${unreadable.join(', ')}`);
    }
    return previous;
  }

  private async commit(keys: [string, string][], books: [string, string][]): Promise<void> {
    const progress = this.storage[recoveryProgress];

    // (c) Keep what is there now.
    let previous: StorageSnapshot;
    try {
      previous = await this.keepCurrent(keys.map(([key]) => key));
    } catch (error) {
      // No record was written.
      this.resume();
      throw error;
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
      // Nothing was changed, but a record that stays could be replayed over later progress.
      const gone = await this.clearJournal();
      if (gone) this.resume();
      throw new RestoreFailedError(gone, `could not write the restore journal: ${String(error)}`);
    }

    try {
      // (e) Delete, then write and read back.
      for (const key of Object.keys(previous.keys)) await progress.delete(key);
      const bookWrites = this.bookWrites;
      for (const id of Object.keys(previous.books)) await bookWrites.deleteBook(id);
      for (const [key, value] of keys) {
        await progress.write(key, value);
        if (progress.read(key) !== value) {
          throw new Error(`${key} did not read back as written`);
        }
      }
      for (const [id, body] of books) {
        await bookWrites.writeBook(id, body);
        if ((await this.books.readBook(id)) !== body) {
          throw new Error(`book ${id} did not read back as written`);
        }
      }
      // (f) Exactly the new progress is there.
      await this.storage.reload();
      if (
        !sameMembers(this.backupKeys(isKeptKey), record.target.keys) ||
        keys.some(([key, value]) => this.storage.progress.read(key) !== value) ||
        !sameMembers(await this.books.bookIds(), record.target.books)
      ) {
        throw new Error('the stored progress is not the restored one');
      }
      await this.storage.flush();
    } catch (error) {
      throw await this.abandon(record, String(error));
    }

    // (g) Clearing the journal commits the restore.
    if (!(await this.clearToCommit())) {
      throw await this.abandon(record, 'the restore journal could not be cleared');
    }
    this.resume();
  }

  /** Rolls a restore back. Writes come back only when that and the clearing are verified. */
  private async abandon(record: JournalRecord, detail: string): Promise<RestoreFailedError> {
    // A rollback is only safe once its record cannot be replayed.
    const rolledBack = (await this.rollBack(record)) && (await this.clearJournal());
    if (rolledBack) this.resume();
    return new RestoreFailedError(rolledBack, detail);
  }

  private async recoverNow(): Promise<'none' | 'rolledBack'> {
    let text: string | null;
    try {
      // Another instance may have written since this one last read.
      await this.storage.reload();
      text = await this.journal.read();
    } catch (error) {
      this.suspend();
      throw new RestoreFailedError(
        false,
        `the progress or its restore journal cannot be read: ${String(error)}`,
      );
    }
    if (text === null) {
      this.resume();
      return 'none';
    }
    this.suspend();
    // Another tab could be writing this record right now.
    if (!this.exclusive) throw new RestoreFailedError(false, NO_LOCK);
    const record = parseJournal(text);
    if (record === null) throw new RestoreFailedError(false, 'the restore journal is damaged');
    if (!(await this.rollBack(record))) {
      throw new RestoreFailedError(false, 'the interrupted restore could not be undone');
    }
    if (!(await this.clearJournal())) {
      throw new RestoreFailedError(false, 'the restore journal could not be cleared');
    }
    this.resume();
    return 'rolledBack';
  }

  /** Puts `previous` back and says whether that was verified. */
  private async rollBack(record: JournalRecord): Promise<boolean> {
    const { previous, target } = record;
    const progress = this.storage[recoveryProgress];
    for (const key of target.keys) await quietly(() => progress.delete(key));
    const bookWrites = this.bookWrites;
    for (const id of target.books) await quietly(() => bookWrites.deleteBook(id));
    for (const [key, value] of Object.entries(previous.keys)) {
      await quietly(() => progress.write(key, value));
    }
    for (const [id, body] of Object.entries(previous.books)) {
      await quietly(() => bookWrites.writeBook(id, body));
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
      const clean =
        target.keys.every((key) => Object.hasOwn(previous.keys, key) || !listedKeys.has(key)) &&
        target.books.every((id) => Object.hasOwn(previous.books, id) || !listedBooks.has(id));
      if (clean) await this.storage.flush();
      return clean;
    } catch {
      return false;
    }
  }

  /** Every `coqui.` key, also those that cannot be read as text. */
  private async storedKeys(): Promise<string[]> {
    const listed = this.backupKeys((key) => key.startsWith(BACKUP_KEY_PREFIX));
    return [...new Set([...listed, ...(await this.storage.rawKeys())])];
  }

  private async stagingNames(): Promise<string[]> {
    return (await this.books.stagingNames?.()) ?? [];
  }

  private async erase(): Promise<void> {
    this.requireExclusive();
    this.suspend();
    try {
      await this.deleteEverything();
    } catch (error) {
      // An earlier restore's record, if there is one, stays until a full erasure.
      if (await this.journalIsGone()) this.resume();
      throw error;
    }
    if (!(await this.clearToCommit())) throw new Error('the restore journal could not be cleared');
    // No record can be replayed now, so writes come back however the last check ends, but only
    // after it: nothing may be written while the erasure is still being verified.
    try {
      const stagedJournals = (await this.journal.stagingNames?.()) ?? [];
      if (stagedJournals.length > 0) {
        throw new ErasureIncompleteError(
          [],
          stagedJournals.map((name) => `journal-staging:${name}`),
        );
      }
    } finally {
      this.resume();
    }
  }

  private async deleteEverything(): Promise<void> {
    const progress = this.storage[recoveryProgress];
    const bookWrites = this.bookWrites;
    await quietly(() => this.storage.reload());
    // A listing that fails here must succeed below for the erasure to resolve.
    let keys = this.backupKeys((key) => key.startsWith(BACKUP_KEY_PREFIX));
    await quietly(async () => {
      keys = await this.storedKeys();
    });
    for (const key of keys) await quietly(() => progress.delete(key));
    let ids: readonly string[] = [];
    await quietly(async () => {
      ids = await this.books.bookIds();
    });
    for (const id of ids) await quietly(() => bookWrites.deleteBook(id));
    let staging: readonly string[] = [];
    await quietly(async () => {
      staging = await this.stagingNames();
    });
    for (const name of staging) {
      await quietly(async () => {
        await this.books.deleteStaging?.(name);
      });
    }
    const staged = (await this.backupStaging?.purgeStaging()) ?? [];
    await this.storage.reload();
    const remainingKeys = await this.storedKeys();
    const remainingBooks = [
      ...(await this.books.bookIds()),
      ...(await this.stagingNames()),
      ...staged.map((name) => `backup-staging:${name}`),
    ];
    if (remainingKeys.length > 0 || remainingBooks.length > 0) {
      throw new ErasureIncompleteError(remainingKeys, remainingBooks);
    }
    await this.storage.flush();
  }
}

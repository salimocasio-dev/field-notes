import {
  BACKUP_FORMAT,
  BACKUP_KEY_PREFIX,
  BACKUP_VERSION,
  BackupFileError,
  type BackupSummary,
  type BookFileStore,
  type Clock,
  type DeletableKeyValueStore,
  isBackupKey,
  type KeyValueStore,
  LEGACY_PALABRAS_KEY,
  LIBRARY_TEXTS_KEY,
  type ListableBookFileStore,
  type ListableKeyValueStore,
  parseTownSave,
  parseWordRecord,
  type ProgressBackup,
  SHARED_PROGRESS_KEY,
  supportsBookIdListing,
  supportsDelete,
  supportsKeyListing,
  VIDEO_SAVED_KEY,
} from '@coqui/contracts';
import { isoWithOffset, parseBackupMade } from './backup-time';
import { PalabrasStore } from './palabras-store';
import {
  clearProgressWrites,
  progressSnapshotRevision,
  replaceProgress,
} from './progress-storage';
import { ProgressStores } from './progress-stores';
import { SharedProgress } from './shared-progress';
import { isList, isObject, own, parseJson } from './stored-json';
import { unreadableCopyKey } from './unreadable-copy';

const languageFileKey = /^coqui\.([^.\s]+)\.palabras\.v1$/;
const townFileKey = /^coqui\.town_[^.\s]+\.town_save$/;
const isTownSaveKey = (key: string): boolean => townFileKey.exec(key)?.[0] === key;
const isReplacedKey = (key: string): boolean => isBackupKey(key) || key === LEGACY_PALABRAS_KEY;
const isErasedKey = (key: string): boolean => key.startsWith(BACKUP_KEY_PREFIX);

interface BackupSnapshot {
  readonly keys: Readonly<Record<string, string>>;
  readonly books: Readonly<Record<string, string>>;
}

// Older providers implement replaceAll and eraseAll but have no snapshot method.
// Serialize those writes with direct captures too, across instances using the same KV.
const queues = new WeakMap<KeyValueStore, Promise<void>>();

async function withStorage<T>(keys: KeyValueStore, action: () => Promise<T>): Promise<T> {
  const previous = queues.get(keys);
  let release!: () => void;
  const current = new Promise<void>((resolve) => { release = resolve; });
  queues.set(keys, current);
  try {
    if (previous !== undefined) await previous;
    return await action();
  } finally {
    if (queues.get(keys) === current) queues.delete(keys);
    release();
  }
}

export interface AppProgressBackupOptions {
  readonly keys: KeyValueStore;
  readonly books: BookFileStore;
  readonly build: string;
  readonly clock: Clock;
  readonly flush: () => Promise<void>;
  readonly onRestored: () => void;
  readonly onErased: () => void;
  readonly storage?: {
    /** Capture keys and books under the same lock as replacement and erasure. */
    snapshot?(): Promise<BackupSnapshot>;
    replaceAll(next: BackupSnapshot): Promise<void>;
    eraseAll(): Promise<void>;
  };
}

interface InspectedBackup {
  readonly summary: BackupSummary;
  readonly keys: ReadonlyMap<string, string>;
  readonly books: ReadonlyMap<string, string>;
}

function damaged(detail: string): never {
  throw new BackupFileError('damaged', detail);
}

function checkTownSave(text: string): void {
  const save = parseTownSave(parseJson(text));
  // Match TownCalendar.parseDayKey without a dependency on the world package.
  const day = save.lastRealDayUtc;
  const ms = Date.parse(`${day}T00:00:00.000Z`);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day) || !Number.isFinite(ms) ||
      new Date(ms).toISOString().slice(0, 10) !== day) {
    throw new RangeError(`Invalid calendar day: "${day}"`);
  }
}

function checkLanguageWords(text: string): number {
  const why = PalabrasStore.checkFile(text);
  if (why !== null) throw new SyntaxError(why);
  const words = own(parseJson(text), 'palabras');
  if (!isObject(words)) return 0;
  const entries = Object.entries(words);
  for (const [key, word] of entries) {
    // WordRecord defaults missing skills, but the scheduler requires these two raw objects.
    if (!isObject(own(word, 'ear')) || !isObject(own(word, 'mouth'))) {
      throw new SyntaxError(`word ${key} must have ear and mouth records`);
    }
    parseWordRecord(word);
  }
  return entries.length;
}

function backupKeys(stored: Readonly<Record<string, string>>): Map<string, string> {
  const keys = new Map<string, string>();
  for (const [key, value] of Object.entries(stored)) {
    if (!isBackupKey(key)) continue;
    const ownRecord = languageFileKey.exec(key)?.[0] === key ||
      key === SHARED_PROGRESS_KEY || isTownSaveKey(key);
    if (value !== '' || !ownRecord) keys.set(key, value);
  }
  for (const [key, value] of keys) {
    if (!isTownSaveKey(key)) continue;
    try {
      checkTownSave(value);
    } catch {
      keys.delete(key);
      const copy = unreadableCopyKey(
        key, value, (candidate) => keys.get(candidate) ?? null, keys.keys(),
      );
      if (copy !== null) keys.set(copy, value);
    }
  }
  return keys;
}

function countEntries(text: string | undefined, skipPlaylists = false): number {
  if (text === undefined) return 0;
  try {
    const list = parseJson(text);
    if (!isList(list)) return 0;
    return list.filter(
      (item) =>
        isObject(item) &&
        typeof item['id'] === 'string' &&
        item['id'] !== '' &&
        (!skipPlaylists || item['kind'] !== 'playlist'),
    ).length;
  } catch {
    return 0;
  }
}

/** Use the sorted Dart map order even for book IDs that look like integer property indices. */
function stringMapJson(entries: ReadonlyMap<string, string>): string {
  const sorted = [...entries.keys()].sort();
  return `{${sorted.map((key) => `${JSON.stringify(key)}:${JSON.stringify(entries.get(key))}`).join(',')}}`;
}

async function quietly(action: () => Promise<void>): Promise<void> {
  try {
    await action();
  } catch {
    // Best effort: keep restoring the rest of the snapshot.
  }
}

/** Flutter's coqui-progress v1 backup on the app's progress space and book store. */
export class AppProgressBackup implements ProgressBackup {
  private readonly keys: KeyValueStore & ListableKeyValueStore & DeletableKeyValueStore;
  private readonly books: BookFileStore & ListableBookFileStore;

  constructor(private readonly options: AppProgressBackupOptions) {
    if (!supportsKeyListing(options.keys) || !supportsDelete(options.keys)) {
      throw new TypeError('keys must be listable and deletable');
    }
    if (!supportsBookIdListing(options.books)) throw new TypeError('books must be listable');
    this.keys = options.keys;
    this.books = options.books;
  }

  async makeFile(): Promise<string> {
    await this.options.flush();
    const storage = this.options.storage;
    const snapshot = await withStorage(this.keys, () =>
      this.captureWithoutLostWrites(storage?.snapshot?.bind(storage) ?? (() => this.capture())),
    );
    const keys = backupKeys(snapshot.keys);
    const books = new Map(Object.entries(snapshot.books));
    const header = JSON.stringify({
      format: BACKUP_FORMAT,
      version: BACKUP_VERSION,
      made: isoWithOffset(this.options.clock.nowMs()),
      build: this.options.build,
    });
    const text = `${header.slice(0, -1)},"keys":${stringMapJson(keys)},"books":${stringMapJson(books)}}`;
    try {
      this.inspectFile(text);
    } catch (error) {
      throw new Error(`no file was made: the backup could not be opened again: ${String(error)}`, {
        cause: error,
      });
    }
    return text;
  }

  private async captureWithoutLostWrites(
    capture: () => Promise<BackupSnapshot>,
  ): Promise<BackupSnapshot> {
    const revision = progressSnapshotRevision(this.keys);
    const snapshot = await capture();
    if (progressSnapshotRevision(this.keys) !== revision) {
      throw new Error('no file was made: progress changed while the backup was being made');
    }
    return snapshot;
  }

  private async capture(): Promise<BackupSnapshot> {
    const keys = new Map<string, string>();
    for (const key of this.keys.keys()) {
      if (!isBackupKey(key)) continue;
      const value = this.keys.read(key);
      if (value === null) throw new Error(`Key ${key} is listed but has no value.`);
      keys.set(key, value);
    }
    const books = new Map<string, string>();
    for (const id of await this.books.bookIds()) {
      const body = await this.books.readBook(id);
      if (body === null) throw new Error(`Book ${id} is listed but has no body.`);
      books.set(id, body);
    }
    return { keys: Object.fromEntries(keys), books: Object.fromEntries(books) };
  }

  inspect(text: string): BackupSummary {
    return this.inspectFile(text).summary;
  }

  private inspectFile(text: string): InspectedBackup {
    let decoded: unknown;
    try {
      decoded = parseJson(text);
    } catch (error) {
      throw new BackupFileError(
        'notBackup',
        error instanceof Error ? error.message : String(error),
      );
    }
    if (!isObject(decoded) || decoded['format'] !== BACKUP_FORMAT) {
      throw new BackupFileError('notBackup', 'not a backup file');
    }
    const version = decoded['version'];
    if (typeof version !== 'number' || !Number.isInteger(version) || version < 1)
      damaged(`version: ${String(version)}`);
    if (version > BACKUP_VERSION)
      throw new BackupFileError('newerVersion', `version ${String(version)}`);
    const made = parseBackupMade(decoded['made']);
    if (made === null) damaged('made');
    const build = decoded['build'];
    if (typeof build !== 'string') damaged('build');

    const keys = new Map<string, string>();
    const rawKeys = decoded['keys'];
    if (!isObject(rawKeys)) damaged('keys');
    for (const [key, value] of Object.entries(rawKeys)) {
      if (!isBackupKey(key)) damaged(`key ${key}`);
      if (typeof value !== 'string') damaged(`value of ${key}`);
      keys.set(key, value);
    }
    const books = new Map<string, string>();
    const rawBooks = decoded['books'];
    if (!isObject(rawBooks)) damaged('books');
    for (const [id, value] of Object.entries(rawBooks)) {
      if (id === '') damaged(`book id ${id}`);
      if (typeof value !== 'string') damaged(`body of book ${id}`);
      books.set(id, value);
    }

    const wordsByLanguage = new Map<string, number>();
    for (const [key, value] of keys) {
      const languageMatch = languageFileKey.exec(key);
      const language = languageMatch?.[0] === key ? languageMatch[1] : undefined;
      if (language !== undefined) {
        try {
          wordsByLanguage.set(language, checkLanguageWords(value));
        } catch (error) {
          damaged(`${key}: ${String(error)}`);
        }
      } else if (key === SHARED_PROGRESS_KEY) {
        const why = SharedProgress.checkFile(value);
        if (why !== null) damaged(`${key}: ${why}`);
      } else if (isTownSaveKey(key)) {
        try {
          checkTownSave(value);
        } catch (error) {
          damaged(`${key}: ${String(error)}`);
        }
      }
    }

    let streakDays = 0;
    let totalMinutes = 0;
    const shared = keys.get(SHARED_PROGRESS_KEY);
    if (shared !== undefined) {
      const stores = new ProgressStores(
        {
          read: (key) => (key === SHARED_PROGRESS_KEY ? shared : null),
          write: () => Promise.resolve(),
        },
        this.options.clock,
      );
      try {
        streakDays = stores.streak;
        totalMinutes = Math.floor(stores.minutes);
      } finally {
        stores.dispose();
      }
    }
    return {
      keys,
      books,
      summary: {
        made,
        build,
        wordsByLanguage: Object.fromEntries(wordsByLanguage),
        streakDays,
        totalMinutes,
        bookCount: countEntries(keys.get(LIBRARY_TEXTS_KEY)),
        savedVideoCount: countEntries(keys.get(VIDEO_SAVED_KEY), true),
      },
    };
  }

  async restore(text: string): Promise<void> {
    const file = this.inspectFile(text);
    await this.options.flush();

    await withStorage(this.keys, () =>
      replaceProgress(this.keys, async () => {
        const storage = this.options.storage;
        if (storage === undefined) {
          await this.restoreDirect(file);
        } else {
          const next = { keys: Object.fromEntries(file.keys), books: Object.fromEntries(file.books) };
          try {
            await storage.replaceAll(next);
          } catch (error) {
            throw new BackupFileError('writeFailed', String(error));
          }
        }
        clearProgressWrites(this.keys, isReplacedKey);
      }),
    );
    this.options.onRestored();
  }

  private async restoreDirect(file: InspectedBackup): Promise<void> {
    const keptKeys = new Map<string, string>();
    const keptBooks = new Map<string, string>();
    try {
      for (const key of this.keys.keys()) {
        if (!isReplacedKey(key)) continue;
        const value = this.keys.read(key);
        if (value !== null) keptKeys.set(key, value);
      }
      for (const id of await this.books.bookIds()) {
        const body = await this.books.readBook(id);
        if (body === null) throw new Error(`Book ${id} is listed but has no body.`);
        keptBooks.set(id, body);
      }
    } catch (error) {
      throw new BackupFileError(
        'writeFailed',
        `could not keep the current progress: ${String(error)}`,
      );
    }

    const writtenKeys: string[] = [];
    const writtenBooks: string[] = [];
    try {
      for (const key of keptKeys.keys()) await this.keys.delete(key);
      for (const id of keptBooks.keys()) await this.books.deleteBook(id);
      for (const [key, value] of file.keys) {
        writtenKeys.push(key);
        await this.keys.write(key, value);
        if (this.keys.read(key) !== value) throw new Error(`${key} did not read back as written`);
      }
      for (const [id, body] of file.books) {
        writtenBooks.push(id);
        await this.books.writeBook(id, body);
      }
    } catch (error) {
      for (const key of writtenKeys) await quietly(() => this.keys.delete(key));
      for (const id of writtenBooks) await quietly(() => this.books.deleteBook(id));
      for (const [key, value] of keptKeys) await quietly(() => this.keys.write(key, value));
      for (const [id, body] of keptBooks) await quietly(() => this.books.writeBook(id, body));
      throw new BackupFileError('writeFailed', String(error));
    }
  }

  async eraseAll(): Promise<void> {
    await this.options.flush();
    await withStorage(this.keys, () =>
      replaceProgress(this.keys, async () => {
        const storage = this.options.storage;
        if (storage === undefined) {
          for (const key of this.keys.keys()) {
            if (isErasedKey(key)) await this.keys.delete(key);
          }
          for (const id of await this.books.bookIds()) await this.books.deleteBook(id);
        } else {
          try {
            await storage.eraseAll();
          } catch (error) {
            throw new BackupFileError('writeFailed', String(error));
          }
        }
        clearProgressWrites(this.keys, isErasedKey);
      }),
    );
    this.options.onErased();
  }
}

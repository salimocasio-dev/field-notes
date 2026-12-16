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
  type ProgressBackup,
  SHARED_PROGRESS_KEY,
  supportsBookIdListing,
  supportsDelete,
  supportsKeyListing,
  VIDEO_SAVED_KEY,
} from '@coqui/contracts';
import { isoWithOffset, parseBackupMade } from './backup-time';
import { PalabrasStore } from './palabras-store';
import { ProgressStores } from './progress-stores';
import { SharedProgress } from './shared-progress';
import { isList, isObject, own, parseJson } from './stored-json';

const languageFileKey = /^coqui\.([^.\s]+)\.palabras\.v1$/;
const townFileKey = /^coqui\.town_[^.\s]+\.town_save$/;

export interface AppProgressBackupOptions {
  readonly keys: KeyValueStore;
  readonly books: BookFileStore;
  readonly build: string;
  readonly clock: Clock;
  readonly flush: () => Promise<void>;
  readonly onRestored: () => void;
  readonly onErased: () => void;
  readonly storage?: {
    replaceAll(next: {
      keys: Readonly<Record<string, string>>;
      books: Readonly<Record<string, string>>;
    }): Promise<void>;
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
  return `{${[...entries].map(([key, value]) => `${JSON.stringify(key)}:${JSON.stringify(value)}`).join(',')}}`;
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
    const keys = new Map<string, string>();
    for (const key of [...this.keys.keys()].filter(isBackupKey).sort()) {
      const value = this.keys.read(key);
      if (value !== null) keys.set(key, value);
    }
    const books = new Map<string, string>();
    for (const id of [...(await this.books.bookIds())].sort()) {
      const body = await this.books.readBook(id);
      if (body === null) throw new Error(`Book ${id} is listed but has no body.`);
      books.set(id, body);
    }
    const header = JSON.stringify({
      format: BACKUP_FORMAT,
      version: BACKUP_VERSION,
      made: isoWithOffset(this.options.clock.nowMs()),
      build: this.options.build,
    });
    return `${header.slice(0, -1)},"keys":${stringMapJson(keys)},"books":${stringMapJson(books)}}`;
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
        const why = PalabrasStore.checkFile(value);
        if (why !== null) damaged(`${key}: ${why}`);
        const words = own(parseJson(value), 'palabras');
        wordsByLanguage.set(language, isObject(words) ? Object.keys(words).length : 0);
      } else if (key === SHARED_PROGRESS_KEY) {
        const why = SharedProgress.checkFile(value);
        if (why !== null) damaged(`${key}: ${why}`);
      } else if (townFileKey.exec(key)?.[0] === key) {
        try {
          const save = parseJson(value);
          if (!isObject(save)) throw new SyntaxError('not an object');
          parseTownSave(save);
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

    const storage = this.options.storage;
    if (storage !== undefined) {
      const next = { keys: Object.fromEntries(file.keys), books: Object.fromEntries(file.books) };
      try {
        await storage.replaceAll(next);
      } catch (error) {
        throw new BackupFileError('writeFailed', String(error));
      }
      this.options.onRestored();
      return;
    }

    const keptKeys = new Map<string, string>();
    const keptBooks = new Map<string, string>();
    try {
      for (const key of this.keys.keys()) {
        if (!isBackupKey(key) && key !== LEGACY_PALABRAS_KEY) continue;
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
    this.options.onRestored();
  }

  async eraseAll(): Promise<void> {
    await this.options.flush();
    const storage = this.options.storage;
    if (storage !== undefined) {
      try {
        await storage.eraseAll();
      } catch (error) {
        throw new BackupFileError('writeFailed', String(error));
      }
      this.options.onErased();
      return;
    }

    for (const key of this.keys.keys()) {
      if (key.startsWith(BACKUP_KEY_PREFIX)) await this.keys.delete(key);
    }
    for (const id of await this.books.bookIds()) await this.books.deleteBook(id);
    this.options.onErased();
  }
}

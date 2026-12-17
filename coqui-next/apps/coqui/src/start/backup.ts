import {
  BackupFileError,
  type BackupSummary,
  type BookFileStore,
  type Clock,
  type DeletableKeyValueStore,
  isBackupKey,
  type KeyValueStore,
  type ListableBookFileStore,
  type ListableKeyValueStore,
  type ProgressBackup,
  SHARED_PROGRESS_KEY,
  supportsKeyListing,
} from '@coqui/contracts';
import type { StorageSnapshot } from '@coqui/platform';
import { AppProgressBackup, type AppProgressBackupOptions, PalabrasStore } from '@coqui/progress';

import { openableTownSave, TOWN_SAVE_KEY, TOWN_UNREADABLE_SAVE_KEY } from './town-engine.ts';

// The package checks the shape of a record only, and writes into a file whatever is stored. Both
// are guarded here: coqui/requests/1593-next-app-needs-next-progress-backup-checks.md.

/** A Town save's key in the storage and in a file, as the package matches it. */
const townSaveKey = /^coqui\.town_[^.\s]+\.town_save$/u;

/** A language's record in a file, as the package matches it. */
const wordRecordKey = /^coqui\.[^.\s]+\.palabras\.v1$/u;

/** Records the app treats as missing when empty, and that a file does not carry empty. */
const leavesOutEmpty = (key: string): boolean =>
  wordRecordKey.test(key) || key === SHARED_PROGRESS_KEY || townSaveKey.test(key);

/**
 * Whether `key` is one of the app's own records: a language's progress, the shared record or a
 * Town save. A feature's key is not: its feature is told when its own write fails.
 */
export const isOwnRecord = leavesOutEmpty;

/** What a run holds that the device did not take, for a file to carry. */
export interface UnsavedProgress {
  /**
   * Per storage key, the newest text this run asked for and the storage is not known to hold.
   * A key another tab has changed since is left out: what that tab saved wins.
   */
  readonly records: () => ReadonlyMap<string, string | null>;
  /** The active Town's key and the engine's own record, when its last save failed. */
  readonly town: () => { readonly key: string; readonly text: string } | null;
  /** Whether another tab has changed `key` since this run last knew it. Changes nothing. */
  readonly overtaken: (key: string) => boolean;
  /** Whether this run has ended: another tab overtook it, a restore or an erase here, or closing. */
  readonly retired: () => boolean;
}

const NOTHING_UNSAVED: UnsavedProgress = {
  records: () => new Map(),
  town: () => null,
  overtaken: () => false,
  retired: () => false,
};

export interface GuardedProgressBackupOptions extends AppProgressBackupOptions {
  readonly unsaved?: UnsavedProgress;
  /**
   * Keys and books together, under the lock a restore holds, and refused while a restore's
   * journal is there: checked inside that lock, by whoever makes this.
   */
  readonly snapshot: () => Promise<StorageSnapshot>;
}

/** How often a file waits for the progress to stand still while its books are read. */
const SNAPSHOT_TRIES = 5;

/** Whether a snapshot's keys are the keys the storage holds now: the same set, the same text. */
function stillStored(
  keys: Readonly<Record<string, string>>,
  storage: ListableKeyValueStore & KeyValueStore,
): boolean {
  const now = [...storage.keys()].filter(isBackupKey);
  const same = (key: string) => storage.read(key) === keys[key];
  return now.length === Object.keys(keys).length && now.every((key) => key in keys && same(key));
}

/** Whether every word of a language's record can be read, as a start and the word lists do. */
export function readableWords(record: string, clock: Clock): boolean {
  // The record alone, in a store that keeps nothing.
  const store = new PalabrasStore({ read: () => record, write: () => Promise.resolve() }, clock);
  try {
    Array.from(store.words);
    for (const skill of ['ear', 'mouth', 'read'] as const) store.due(skill);
    return true;
  } catch {
    return false;
  } finally {
    store.dispose();
  }
}

/** Puts `text` under `base`, or the first numbered key after it that nothing else is under. */
function keepAside(values: Map<string, string>, base: string, text: string): void {
  let key = base;
  for (let n = 2; (values.get(key) ?? '') !== ''; n += 1) {
    if (values.get(key) === text) return;
    key = `${base}_${String(n)}`;
  }
  values.set(key, text);
}

/** What goes into a file: a Town save the app cannot open goes beside its key, not under it. */
function exportValues(
  stored: Readonly<Record<string, string>>,
  unsaved: UnsavedProgress,
): Map<string, string> {
  const values = new Map<string, string>();
  for (const [key, value] of Object.entries(stored)) {
    // Any other empty key is a marker a feature reads, and goes into the file as it is.
    if (value !== '' || !leavesOutEmpty(key)) values.set(key, value);
  }
  // The device may not have taken the last saves, for example when it is full. A feature is told
  // when its own write fails and owns that: only the app's own records, its progress and its
  // Town saves, are laid over.
  for (const [key, text] of unsaved.records()) {
    if (!leavesOutEmpty(key)) continue;
    if (text === null || text === '') values.delete(key);
    else values.set(key, text);
  }
  for (const [key, value] of [...values]) {
    if (!townSaveKey.test(key) || openableTownSave(value) !== null) continue;
    values.delete(key);
    const beside = key.slice(0, -TOWN_SAVE_KEY.length) + TOWN_UNREADABLE_SAVE_KEY;
    keepAside(values, beside, value);
  }
  const town = unsaved.town();
  if (town !== null && !unsaved.overtaken(town.key)) values.set(town.key, town.text);
  return values;
}

/** `AppProgressBackup` that neither takes nor makes a file this app could not start from. */
export class GuardedProgressBackup implements ProgressBackup {
  private readonly stored: AppProgressBackup;
  private readonly clock: Clock;
  /** The files being made now. */
  private readonly making = new Set<Promise<string>>();

  constructor(private readonly options: GuardedProgressBackupOptions) {
    this.clock = options.clock;
    this.stored = new AppProgressBackup(options);
  }

  makeFile(): Promise<string> {
    const made = this.make();
    this.making.add(made);
    const done = (): void => {
      this.making.delete(made);
    };
    made.then(done, done);
    return made;
  }

  /** Resolves when no file is being made. A run that ends waits for this first. */
  async filesMade(): Promise<void> {
    while (this.making.size > 0) await Promise.allSettled([...this.making]);
  }

  private async make(): Promise<string> {
    const { options } = this;
    const unsaved = options.unsaved ?? NOTHING_UNSAVED;
    const { keys: live } = options;
    if (!supportsKeyListing(live)) throw new TypeError('keys must be listable');
    let values = new Map<string, string>();
    let books: Readonly<Record<string, string>> = {};
    const refuse = () => Promise.reject(new Error('an export writes nothing'));
    const keys: KeyValueStore & DeletableKeyValueStore & ListableKeyValueStore = {
      read: (key) => values.get(key) ?? null,
      keys: () => values.keys(),
      write: refuse,
      delete: refuse,
    };
    const bookFiles: BookFileStore & ListableBookFileStore = {
      readBook: (id) => Promise.resolve(books[id] ?? null),
      bookIds: () => Promise.resolve(Object.keys(books)),
      writeBook: refuse,
      deleteBook: refuse,
    };
    const exporter = new AppProgressBackup({
      ...options,
      keys,
      books: bookFiles,
      flush: async () => {
        await options.flush();
        // The keys are read before the books, and a save can land in between: a snapshot counts
        // only if the storage still holds its keys. Then, in one step, snapshot, storage and what
        // this run holds unsaved belong together.
        let snapshot = await options.snapshot();
        for (let tries = 1; !stillStored(snapshot.keys, live); tries += 1) {
          if (tries === SNAPSHOT_TRIES) throw new Error('no file was made: progress kept changing');
          snapshot = await options.snapshot();
        }
        // A run that has ended holds nothing that is newer: it would make the file of whatever
        // another tab or a restore left, and call it its own.
        if (unsaved.retired()) throw new Error('no file was made: the app started again meanwhile');
        // No await from the comparison to here: this run's newer saves are not replaced by older.
        values = exportValues(snapshot.keys, unsaved);
        books = snapshot.books;
      },
    });
    const text = await exporter.makeFile();
    try {
      this.inspect(text);
    } catch (error) {
      const message = `no file was made: the backup could not be opened again: ${String(error)}`;
      throw new Error(message, { cause: error });
    }
    return text;
  }

  inspect(text: string): BackupSummary {
    const summary = this.stored.inspect(text);
    const { keys } = JSON.parse(text) as { readonly keys: Readonly<Record<string, string>> };
    for (const [key, value] of Object.entries(keys)) {
      if (townSaveKey.test(key) && openableTownSave(value) === null) {
        throw new BackupFileError('damaged', `${key}: not a save the Town can open`);
      }
      if (wordRecordKey.test(key) && !readableWords(value, this.clock)) {
        throw new BackupFileError('damaged', `${key}: a word cannot be read`);
      }
    }
    return summary;
  }

  async restore(text: string): Promise<void> {
    // Before anything is flushed, journaled or replaced.
    this.inspect(text);
    await this.stored.restore(text);
  }

  eraseAll(): Promise<void> {
    return this.stored.eraseAll();
  }
}

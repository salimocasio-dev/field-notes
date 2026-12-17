import {
  BackupFileError,
  type BackupSummary,
  type Clock,
  type DeletableKeyValueStore,
  type KeyValueStore,
  type ListableKeyValueStore,
  listKeys,
  type ProgressBackup,
  SHARED_PROGRESS_KEY,
} from '@coqui/contracts';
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

/** What a run holds that the device did not take, for a file to carry. */
export interface UnsavedProgress {
  /** Per storage key, the newest text this run asked for and the storage is not known to hold. */
  readonly records: () => ReadonlyMap<string, string | null>;
  /** The active Town's key and the engine's own record, when its last save failed. */
  readonly town: () => { readonly key: string; readonly text: string } | null;
}

const NOTHING_UNSAVED: UnsavedProgress = { records: () => new Map(), town: () => null };

export interface GuardedProgressBackupOptions extends AppProgressBackupOptions {
  readonly unsaved?: UnsavedProgress;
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
function exportValues(stored: KeyValueStore, unsaved: UnsavedProgress): Map<string, string> {
  const values = new Map<string, string>();
  for (const key of listKeys(stored)) {
    const value = stored.read(key);
    // Any other empty key is a marker a feature reads, and goes into the file as it is.
    if (value !== null && (value !== '' || !leavesOutEmpty(key))) values.set(key, value);
  }
  // The device may not have taken the last saves, for example when it is full. A feature is told
  // when its own write fails and owns that: only the records of the app's progress are laid over.
  for (const [key, text] of unsaved.records()) {
    if (!wordRecordKey.test(key) && key !== SHARED_PROGRESS_KEY) continue;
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
  if (town !== null) values.set(town.key, town.text);
  return values;
}

/** The storage as the export sees it, taken when its keys are listed. Nothing is changed. */
function exportView(stored: KeyValueStore, unsaved: UnsavedProgress): KeyValueStore {
  let values = new Map<string, string>();
  const refuse = () => Promise.reject(new Error('an export writes nothing'));
  const view: KeyValueStore & DeletableKeyValueStore & ListableKeyValueStore = {
    read: (key) => values.get(key) ?? null,
    write: refuse,
    delete: refuse,
    keys: () => {
      values = exportValues(stored, unsaved);
      return values.keys();
    },
  };
  return view;
}

/** `AppProgressBackup` that neither takes nor makes a file this app could not start from. */
export class GuardedProgressBackup implements ProgressBackup {
  private readonly stored: AppProgressBackup;
  private readonly exporter: AppProgressBackup;
  private readonly clock: Clock;

  constructor(options: GuardedProgressBackupOptions) {
    this.clock = options.clock;
    this.stored = new AppProgressBackup(options);
    this.exporter = new AppProgressBackup({ ...options, keys: exportView(options.keys, options.unsaved ?? NOTHING_UNSAVED) });
  }

  async makeFile(): Promise<string> {
    const text = await this.exporter.makeFile();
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

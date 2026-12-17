import {
  BackupFileError,
  type BackupSummary,
  type Clock,
  type DeletableKeyValueStore,
  type KeyValueStore,
  type ListableKeyValueStore,
  listKeys,
  type ProgressBackup,
} from '@coqui/contracts';
import { AppProgressBackup, type AppProgressBackupOptions, PalabrasStore } from '@coqui/progress';

import { openableTownSave, TOWN_SAVE_KEY, TOWN_UNREADABLE_SAVE_KEY } from './town-engine.ts';

// The package checks the shape of a record only, and writes into a file whatever is stored. Both
// are guarded here: coqui/requests/1593-next-app-needs-next-progress-backup-checks.md.

/** A Town save's key in the storage and in a file, as the package matches it. */
const townSaveKey = /^coqui\.town_[^.\s]+\.town_save$/u;

/** A language's record in a file, as the package matches it. */
const wordRecordKey = /^coqui\.[^.\s]+\.palabras\.v1$/u;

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
function exportValues(stored: KeyValueStore): Map<string, string> {
  const values = new Map<string, string>();
  for (const key of listKeys(stored)) {
    const value = stored.read(key);
    // The app treats an empty record as missing, and an empty record is not a file's to carry.
    if (value !== null && value !== '') values.set(key, value);
  }
  for (const [key, value] of [...values]) {
    if (!townSaveKey.test(key) || openableTownSave(value) !== null) continue;
    values.delete(key);
    const beside = key.slice(0, -TOWN_SAVE_KEY.length) + TOWN_UNREADABLE_SAVE_KEY;
    keepAside(values, beside, value);
  }
  return values;
}

/** The storage as the export sees it, taken when its keys are listed. Nothing is changed. */
function exportView(stored: KeyValueStore): KeyValueStore {
  let values = new Map<string, string>();
  const refuse = () => Promise.reject(new Error('an export writes nothing'));
  const view: KeyValueStore & DeletableKeyValueStore & ListableKeyValueStore = {
    read: (key) => values.get(key) ?? null,
    write: refuse,
    delete: refuse,
    keys: () => {
      values = exportValues(stored);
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

  constructor(options: AppProgressBackupOptions) {
    this.clock = options.clock;
    this.stored = new AppProgressBackup(options);
    this.exporter = new AppProgressBackup({ ...options, keys: exportView(options.keys) });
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

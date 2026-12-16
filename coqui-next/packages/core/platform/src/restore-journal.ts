// Where an unfinished restore is written down, so it can be undone after the app was killed.
import { nativeStoragePlugin, type NativeStoragePlugin } from './plugins';
import { SingleStoreDatabase } from './idb';

export interface RestoreJournal {
  read(): Promise<string | null>;
  /** Replaces the record; a failed write never leaves half a record. */
  write(text: string): Promise<void>;
  clear(): Promise<void>;
  /** Temporary files an interrupted write left behind. IndexedDB has none. */
  stagingNames?(): Promise<readonly string[]>;
}

const DATABASE = 'coqui_restore_journal';
const STORE = 'journal';
const RECORD = 'restore';

/** Its own IndexedDB database, so `coqui_books` keeps its schema. */
export function createWebRestoreJournal(idb?: IDBFactory): RestoreJournal {
  const db = new SingleStoreDatabase(idb, DATABASE, 1, STORE);
  const onError = (name: string | null, message: string | null): Error =>
    new Error(`IndexedDB restore journal failed: ${String(name)}: ${String(message)}`);
  return {
    read: () =>
      db.run({
        mode: 'readonly',
        action: (store) => store.get(RECORD),
        result: (request) => {
          const value: unknown = request.result;
          if (value === undefined || value === null) return null;
          if (typeof value === 'string') return value;
          throw new Error('The restore journal is not text');
        },
        onError,
      }),
    write: (text) =>
      db.run({
        mode: 'readwrite',
        action: (store) => store.put(text, RECORD),
        result: () => undefined,
        onError,
      }),
    clear: () =>
      db.run({
        mode: 'readwrite',
        action: (store) => store.delete(RECORD),
        result: () => undefined,
        onError,
      }),
  };
}

/** `coqui_restore_journal.json` in the app's support folder. */
export function createNativeRestoreJournal(
  plugin: NativeStoragePlugin = nativeStoragePlugin,
): RestoreJournal {
  return {
    read: async () => (await plugin.journalRead()).text ?? null,
    write: (text) => plugin.journalWrite({ text }),
    clear: () => plugin.journalClear(),
    stagingNames: async () => (await plugin.journalStagingNames()).names,
  };
}

/** For tests. */
export function createMemoryRestoreJournal(): RestoreJournal {
  let record: string | null = null;
  return {
    read: () => Promise.resolve(record),
    write: (text) => {
      record = text;
      return Promise.resolve();
    },
    clear: () => {
      record = null;
      return Promise.resolve();
    },
  };
}

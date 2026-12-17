// Where an installed pack is kept: one record per pack, so that replacing a pack is one write.
import type { MediaPackId } from './pins.ts';

export interface StoredMediaFile {
  readonly path: string;
  readonly bytes: Uint8Array;
  readonly sha256: string;
}

export interface StoredMediaPack {
  readonly id: MediaPackId;
  /** The archive's size and SHA-256 that it was installed under. */
  readonly archiveBytes: number;
  readonly archiveSha256: string;
  readonly files: readonly StoredMediaFile[];
}

export interface MediaBlobStore {
  read(id: MediaPackId): Promise<StoredMediaPack | null>;
  /** Replaces the stored pack whole, or leaves the old one as it was. */
  replace(pack: StoredMediaPack): Promise<void>;
  remove(id: MediaPackId): Promise<void>;
}

const DB_NAME = 'coqui.media';
const STORE = 'packs';

/** The store in IndexedDB: a `put` is one transaction, so a failed one leaves the old record. */
export function createIndexedDbMediaStore(factory?: IDBFactory): MediaBlobStore {
  let opening: Promise<IDBDatabase> | null = null;
  const open = (): Promise<IDBDatabase> => {
    opening ??= new Promise((resolve, reject) => {
      const request = (factory ?? indexedDB).open(DB_NAME, 1);
      request.onupgradeneeded = () => {
        if (!request.result.objectStoreNames.contains(STORE)) request.result.createObjectStore(STORE);
      };
      request.onsuccess = () => {
        const db = request.result;
        db.onversionchange = () => {
          db.close();
          opening = null;
        };
        resolve(db);
      };
      request.onerror = () => {
        opening = null;
        reject(new Error('The media store could not be opened.'));
      };
    });
    return opening;
  };
  const run = async <T>(
    mode: IDBTransactionMode,
    action: (store: IDBObjectStore) => IDBRequest<T>,
  ): Promise<T> => {
    const db = await open();
    return new Promise((resolve, reject) => {
      const transaction = db.transaction(STORE, mode);
      const request = action(transaction.objectStore(STORE));
      transaction.oncomplete = () => {
        resolve(request.result);
      };
      transaction.onerror = () => {
        reject(new Error('The media store could not be written.'));
      };
      transaction.onabort = () => {
        reject(new Error('The media store could not be written.'));
      };
    });
  };
  return {
    read: async (id) => ((await run('readonly', (store) => store.get(id))) as StoredMediaPack | undefined) ?? null,
    replace: async (pack) => {
      await run('readwrite', (store) => store.put(pack, pack.id));
    },
    remove: async (id) => {
      await run('readwrite', (store) => store.delete(id));
    },
  };
}

// The IndexedDB plumbing of web_book_file_store.dart, shared with the restore journal.

export interface StoreOperation<T> {
  mode: IDBTransactionMode;
  action(store: IDBObjectStore): IDBRequest;
  /** Read after the transaction committed. */
  result(request: IDBRequest): T;
  onError(name: string | null, message: string | null): Error;
}

/** One database with one object store, opened at first use and reopened when lost. */
export class SingleStoreDatabase {
  private opening: Promise<IDBDatabase> | null = null;
  private opened: IDBDatabase | null = null;

  constructor(
    private readonly factory: IDBFactory | undefined,
    private readonly name: string,
    private readonly version: number,
    private readonly store: string,
  ) {}

  private forget(db: IDBDatabase): void {
    if (this.opened === db) {
      this.opened = null;
      this.opening = null;
    }
  }

  private open(): Promise<IDBDatabase> {
    if (this.opening !== null) return this.opening;
    const opening = this.openDatabase();
    this.opening = opening;
    opening.catch(() => {
      if (this.opening === opening) this.opening = null;
    });
    return opening;
  }

  private openDatabase(): Promise<IDBDatabase> {
    return new Promise((resolve, reject) => {
      let settled = false;
      const fail = (why: string): void => {
        if (settled) return;
        settled = true;
        reject(new Error(`IndexedDB "${this.name}" could not be opened: ${why}`));
      };
      try {
        const request = (this.factory ?? globalThis.indexedDB).open(this.name, this.version);
        request.onupgradeneeded = () => {
          const db = request.result;
          if (!db.objectStoreNames.contains(this.store)) db.createObjectStore(this.store);
        };
        request.onsuccess = () => {
          if (settled) return;
          settled = true;
          const db = request.result;
          db.onversionchange = () => {
            db.close();
            this.forget(db);
          };
          db.onclose = () => {
            this.forget(db);
          };
          this.opened = db;
          resolve(db);
        };
        request.onerror = () => {
          fail(`${String(request.error?.name)}: ${String(request.error?.message)}`);
        };
        request.onblocked = () => {
          fail('blocked');
        };
      } catch (error) {
        fail(String(error));
      }
    });
  }

  /** Resolves on the transaction's `complete`; rejects on `error`, `abort` or a throw. */
  async run<T>(operation: StoreOperation<T>): Promise<T> {
    const db = await this.open();
    return new Promise<T>((resolve, reject) => {
      let settled = false;
      let transaction: IDBTransaction | null = null;
      let request: IDBRequest | null = null;
      const refuse = (error: Error): void => {
        if (settled) return;
        settled = true;
        reject(error);
      };
      const fail = (): void => {
        const error = transaction?.error ?? request?.error ?? null;
        refuse(operation.onError(error?.name ?? null, error?.message ?? null));
      };
      try {
        const tx = db.transaction(this.store, operation.mode);
        transaction = tx;
        tx.oncomplete = () => {
          if (settled || request === null) return;
          settled = true;
          try {
            resolve(operation.result(request));
          } catch (error) {
            reject(error instanceof Error ? error : new Error(String(error)));
          }
        };
        tx.onerror = fail;
        tx.onabort = fail;
        request = operation.action(tx.objectStore(this.store));
      } catch (error) {
        if (transaction === null) {
          this.opening = null;
          this.opened = null;
        }
        refuse(operation.onError(null, String(error)));
      }
    });
  }
}

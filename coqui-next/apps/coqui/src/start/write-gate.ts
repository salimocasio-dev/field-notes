import {
  supportsBookIdListing,
  type BookFileStore,
  type DeletableKeyValueStore,
  type KeyValueStore,
  type ListableKeyValueStore,
} from '@coqui/contracts';

export type GatedStore = KeyValueStore & DeletableKeyValueStore & ListableKeyValueStore;

/** A space of the app's storage: `prefix` makes its keys the storage's own. */
export type SpaceOfStorage = GatedStore & { readonly prefix: string };

/**
 * Stands between one run's writers and its storage, so that nothing old is written over something
 * newer: a restored or erased progress, the next run's, or what another browser tab saved.
 */
export interface WriteGate {
  /** `store`, with its writes and deletes behind the gate. Reads pass through. */
  wrap(store: SpaceOfStorage): GatedStore;
  /** `books`, with its writes and deletes behind the gate. */
  wrapBooks(books: BookFileStore): BookFileStore;
  /**
   * Runs a replace or an erase with every write held. When it succeeds the run is over: the gate
   * is retired. When it fails the held writes go through in the order they were made, unless
   * `keepsRun` says what is stored can no longer be trusted: then the gate is retired too.
   * `work` must not write through the gate, or it would wait for itself. Rejects without running
   * `work` once the gate is retired.
   */
  replacing(work: () => Promise<void>, keepsRun: (error: unknown) => boolean): Promise<void>;
  /** Resolves when no replace or erase is running, and so no write is held. */
  settled(): Promise<void>;
  /** From now on every write and delete is dropped, held ones included. There is no way back. */
  retire(): void;
  readonly retired: boolean;
  /** Resolves when nothing handed to the storage is still under way. */
  drained(): Promise<void>;
  /** The storage says another tab changed `key`; null when all of it was cleared. */
  readonly changedElsewhere: (key: string | null) => void;
}

export interface WriteGateOptions {
  /**
   * In a browser other tabs write to the same storage, so what is stored is compared with what
   * this run knows before anything is written. A phone has one page, and its reads are cached and
   * its writes late: there is nothing to compare.
   */
  readonly sharedWithOtherTabs: boolean;
  /** Another tab has written: this run's memory is old. Called once, with the gate retired. */
  readonly onStale: () => void;
}

export function createWriteGate({ sharedWithOtherTabs, onStale }: WriteGateOptions): WriteGate {
  let running = 0;
  let retired = false;
  let stale = false;
  let held: (() => void)[] = [];
  let waiting: (() => void)[] = [];
  const underWay = new Set<Promise<unknown>>();
  // Per storage key, the text this run first read or last wrote; null for no value.
  const known = new Map<string, string | null>();

  const release = (): void => {
    const writes = held;
    held = [];
    for (const write of writes) write();
    if (running > 0) return;
    const waiters = waiting;
    waiting = [];
    for (const done of waiters) done();
  };

  const retire = (): void => {
    retired = true;
    release();
  };

  const goStale = (): void => {
    retire();
    if (stale) return;
    stale = true;
    onStale();
  };

  const hand = (action: () => Promise<void>): Promise<void> => {
    const operation = action();
    underWay.add(operation);
    const done = () => {
      underWay.delete(operation);
    };
    operation.then(done, done);
    return operation;
  };

  const change = (action: () => Promise<void>): Promise<void> => {
    if (retired) return Promise.resolve();
    if (running === 0) return hand(action);
    return new Promise<void>((resolve, reject) => {
      held.push(() => {
        if (retired) resolve();
        else hand(action).then(resolve, reject);
      });
    });
  };

  /** Hands over a change of `key` to `next`, unless another tab has changed it. */
  const unlessChangedElsewhere = (
    key: string,
    next: string | null,
    read: () => string | null,
    apply: () => Promise<void>,
  ): Promise<void> => {
    if (!sharedWithOtherTabs) return apply();
    const stored = read();
    if (stored === next) {
      known.set(key, stored);
      return Promise.resolve();
    }
    if (known.has(key) && known.get(key) !== stored) {
      goStale();
      return Promise.resolve();
    }
    const done = apply();
    // What the storage really holds: a full or blocked one did not take the change.
    known.set(key, read());
    return done;
  };

  return {
    wrap: (store) => ({
      read(key) {
        const value = store.read(key);
        const full = `${store.prefix}${key}`;
        if (sharedWithOtherTabs && !known.has(full)) known.set(full, value);
        return value;
      },
      keys: () => store.keys(),
      write: (key, value) =>
        change(() =>
          unlessChangedElsewhere(
            `${store.prefix}${key}`,
            value,
            () => store.read(key),
            () => store.write(key, value),
          ),
        ),
      delete: (key) =>
        change(() =>
          unlessChangedElsewhere(
            `${store.prefix}${key}`,
            null,
            () => store.read(key),
            () => store.delete(key),
          ),
        ),
    }),
    wrapBooks(books) {
      const gated: BookFileStore = {
        writeBook: (id, content) => change(() => books.writeBook(id, content)),
        readBook: (id) => books.readBook(id),
        deleteBook: (id) => change(() => books.deleteBook(id)),
      };
      return supportsBookIdListing(books)
        ? Object.assign(gated, { bookIds: () => books.bookIds() })
        : gated;
    },
    async replacing(work, keepsRun) {
      if (retired) throw new Error('this run is over');
      running += 1;
      try {
        await work();
        retired = true;
      } catch (error) {
        if (!keepsRun(error)) retired = true;
        throw error;
      } finally {
        running -= 1;
        if (running === 0 || retired) release();
      }
    },
    settled: () =>
      running === 0
        ? Promise.resolve()
        : new Promise<void>((done) => {
            waiting.push(done);
          }),
    retire,
    get retired() {
      return retired;
    },
    async drained() {
      while (underWay.size > 0) await Promise.allSettled([...underWay]);
    },
    changedElsewhere: (key) => {
      if (sharedWithOtherTabs && (key === null || known.has(key))) goStale();
    },
  };
}

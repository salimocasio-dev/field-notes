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
  /**
   * Per storage key, the newest text (null for a delete) this run asked for that the storage is
   * not known to hold: refused, dropped by a full storage, held or still under way. Empty once
   * the gate is retired. A key another tab has changed since is left out: that tab's text wins.
   */
  unsaved(): ReadonlyMap<string, string | null>;
  /**
   * What an export lays over what `ProgressStorage.snapshot` read. In a browser that is
   * `unsaved()`. A phone's snapshot is read again from the device, which may not hold what its
   * plugin said it took: there it is the newest text asked for per key, taken or not.
   */
  newest(): ReadonlyMap<string, string | null>;
  /** Whether another tab has changed `key` since this run last knew it. Writes nothing. */
  overtaken(key: string): boolean;
  /**
   * Asks the storage again for each key that is still `unsaved()` and that `isOwn` accepts: the
   * newest text asked for, through the same check as any write, so that what another tab saved since
   * is never written over. A key `isOwn` leaves out is its writer's to ask for again. Resolves when
   * those writes have finished, taken or refused. Nothing once the gate is retired.
   */
  rewriteUnsaved(isOwn: (key: string) => boolean): Promise<void>;
  /**
   * A phone's cache holds a value as soon as the plugin has answered, so a plugin that dropped a
   * write still looks as if it had taken it. After the storage has been read again from the device
   * (`reload`), compares the newest text asked for of each key `isOwn` accepts with what is read now,
   * and puts every mismatch back into `unsaved()`, with its way to ask again. Such a key stays
   * unsaved until a later call finds the device holding it. With `readable` false the device could
   * not be read, and every such key counts as unconfirmed. Returns how many keys are unsaved. A
   * browser's reads are its storage's own: nothing there is an echo, and this returns 0.
   */
  confirmAgainstStorage(isOwn: (key: string) => boolean, readable: boolean): number;
  /** Whether a key is waiting to be found on the device by `confirmAgainstStorage`. */
  waitsForDevice(): boolean;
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
  // Per storage key, the newest request that is not confirmed in storage, and how to ask again.
  const unsaved = new Map<
    string,
    { readonly text: string | null; readonly again: () => Promise<void> }
  >();
  // A phone only: per storage key, the newest text this run asked for. Empty once retired.
  const asked = new Map<string, string | null>();
  // Per storage key, how to ask again for the newest request. Empty once retired.
  const redo = new Map<string, () => Promise<void>>();
  // A phone only: keys the device did not hold when it was read back. They stay unsaved until it does.
  const suspect = new Set<string>();
  // Per storage key, how to read what is stored now.
  const readers = new Map<string, () => string | null>();
  // No reader: this run never touched the key. Otherwise the value as read counts, null included:
  // another tab deleted the record (a start over, or a restore of a file without it).
  const overtaken = (key: string): boolean => {
    if (!sharedWithOtherTabs || !known.has(key)) return false;
    const read = readers.get(key);
    return read !== undefined && known.get(key) !== read();
  };

  const release = (): void => {
    const writes = held;
    held = [];
    for (const write of writes) write();
    if (running > 0) return;
    const waiters = waiting;
    waiting = [];
    for (const done of waiters) done();
  };

  // Read through a function: `end` sets it where the compiler cannot see.
  const isRetired = (): boolean => retired;

  const end = (): void => {
    retired = true;
    unsaved.clear();
    asked.clear();
    redo.clear();
    suspect.clear();
  };

  const retire = (): void => {
    end();
    release();
  };

  /**
   * Remembers `text` as the newest request for `key` until `request` has resolved and reading the
   * key gives `text` back. A newer request replaces it; an older one finishing late clears nothing.
   */
  const track = (
    key: string,
    text: string | null,
    read: () => string | null,
    request: Promise<void>,
    again: () => Promise<void>,
  ): Promise<void> => {
    readers.set(key, read);
    if (retired) return request;
    if (!sharedWithOtherTabs) asked.set(key, text);
    const entry = { text, again };
    unsaved.set(key, entry);
    redo.set(key, again);
    const settle = (): void => {
      // A key the device did not hold when it was read back is confirmed by reading it back again.
      if (unsaved.get(key) === entry && read() === text && !suspect.has(key)) unsaved.delete(key);
    };
    request.then(settle, settle);
    return request;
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

  /** A write (or, for null, a delete) of `key` of `store`, behind the gate and tracked. */
  const put = (store: SpaceOfStorage, key: string, value: string | null): Promise<void> => {
    const full = `${store.prefix}${key}`;
    const request = change(() =>
      unlessChangedElsewhere(
        full,
        value,
        () => store.read(key),
        () => (value === null ? store.delete(key) : store.write(key, value)),
      ),
    );
    return track(full, value, () => store.read(key), request, () => put(store, key, value));
  };

  const unsavedNow = (): ReadonlyMap<string, string | null> =>
    new Map([...unsaved].filter(([key]) => !overtaken(key)).map(([key, { text }]) => [key, text]));

  return {
    wrap: (store) => ({
      read(key) {
        const value = store.read(key);
        const full = `${store.prefix}${key}`;
        readers.set(full, () => store.read(key));
        if (sharedWithOtherTabs && !known.has(full)) known.set(full, value);
        return value;
      },
      keys: () => store.keys(),
      write: (key, value) => put(store, key, value),
      delete: (key) => put(store, key, null),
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
        end();
      } catch (error) {
        if (!keepsRun(error)) end();
        throw error;
      } finally {
        running -= 1;
        if (running === 0 || isRetired()) release();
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
    unsaved: unsavedNow,
    newest: () => (sharedWithOtherTabs ? unsavedNow() : new Map(asked)),
    overtaken,
    async rewriteUnsaved(isOwn) {
      // The asks are taken first: asking again replaces an entry, and an entry cleared by a write
      // that finishes at once must not be asked for twice.
      const again = [...unsaved]
        .filter(([key]) => isOwn(key) && !overtaken(key))
        .map(([, entry]) => entry.again);
      await Promise.allSettled(again.map((ask) => (retired ? Promise.resolve() : ask())));
    },
    waitsForDevice: () => suspect.size > 0,
    confirmAgainstStorage(isOwn, readable) {
      if (retired || sharedWithOtherTabs) return 0;
      let held = 0;
      for (const [key, text] of asked) {
        if (!isOwn(key)) continue;
        const again = redo.get(key);
        const read = readers.get(key);
        if (again === undefined || read === undefined) continue;
        if (readable && read() === text) {
          // The device holds it: what was asked for is saved.
          suspect.delete(key);
          if (unsaved.get(key)?.text === text) unsaved.delete(key);
          continue;
        }
        suspect.add(key);
        if (unsaved.get(key)?.text !== text) unsaved.set(key, { text, again });
        held += 1;
      }
      return held;
    },
  };
}

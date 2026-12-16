import type {
  DeletableKeyValueStore,
  KeyValueStore,
  ListableKeyValueStore,
} from '@coqui/contracts';

export type GatedStore = KeyValueStore & DeletableKeyValueStore & ListableKeyValueStore;

/**
 * Stands between one run's writers and its storage, so that old progress is never written over a
 * restored or erased one. `ProgressStorage` refuses writes only while it works and allows them
 * again as soon as it is done, when the run's memory still holds the old progress.
 */
export interface WriteGate {
  /** `store`, with its writes and deletes behind the gate. Reads pass through. */
  wrap(store: GatedStore): GatedStore;
  /**
   * Runs a replace or an erase with every write held. When it succeeds, the held writes and all
   * later ones are dropped for good. When it fails, they go through in the order they were made.
   * `work` must not write through the gate, or it would wait for itself.
   */
  replacing(work: () => Promise<void>): Promise<void>;
  /** Resolves when no replace or erase is running, and so no write is held. */
  settled(): Promise<void>;
}

export function createWriteGate(): WriteGate {
  let running = 0;
  let dropping = false;
  let held: (() => void)[] = [];
  let waiting: (() => void)[] = [];

  const change = (action: () => Promise<void>): Promise<void> => {
    if (dropping) return Promise.resolve();
    if (running === 0) return action();
    return new Promise<void>((resolve, reject) => {
      held.push(() => {
        if (dropping) resolve();
        else action().then(resolve, reject);
      });
    });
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

  return {
    wrap: (store) => ({
      read: (key) => store.read(key),
      keys: () => store.keys(),
      write: (key, value) => change(() => store.write(key, value)),
      delete: (key) => change(() => store.delete(key)),
    }),
    async replacing(work) {
      running += 1;
      try {
        await work();
        dropping = true;
      } finally {
        running -= 1;
        if (running === 0 || dropping) release();
      }
    },
    settled: () =>
      running === 0
        ? Promise.resolve()
        : new Promise<void>((done) => {
            waiting.push(done);
          }),
  };
}

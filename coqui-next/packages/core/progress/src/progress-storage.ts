import type { KeyValueStore } from '@coqui/contracts';

interface PendingWrite {
  readonly value: string;
  readonly done: Promise<void>;
  readonly delayed: boolean;
}

const pendingByStore = new WeakMap<KeyValueStore, Map<string, PendingWrite>>();

export function safeRead(kv: KeyValueStore, key: string): string | null {
  try {
    return kv.read(key);
  } catch {
    return null;
  }
}

/** Keep read-after-write for adapters whose synchronous read cache updates on completion. */
export function readProgress(kv: KeyValueStore, key: string): string | null {
  const pending = pendingByStore.get(kv)?.get(key);
  return pending?.delayed === true ? pending.value : safeRead(kv, key);
}

/** Match palabras.js on write failure, keeping in-memory state. */
export function safeWrite(kv: KeyValueStore, key: string, value: string): void {
  let queue = pendingByStore.get(kv);
  if (queue === undefined) {
    queue = new Map();
    pendingByStore.set(kv, queue);
  }
  const pending = queue.get(key);
  const write = () => {
    try {
      return kv.write(key, value).catch(() => {});
    } catch {
      return Promise.resolve();
    }
  };
  const done = pending?.delayed === true ? pending.done.then(write) : write();
  const entry = { value, done, delayed: pending?.delayed === true || safeRead(kv, key) !== value };
  const writes = queue;
  writes.set(key, entry);
  void done.then(() => {
    if (writes.get(key) === entry) writes.delete(key);
  });
}

export async function drainProgressWrites(kv: KeyValueStore): Promise<void> {
  const queue = pendingByStore.get(kv);
  while (queue !== undefined && queue.size > 0) {
    await Promise.all(Array.from(queue.values(), (entry) => entry.done));
  }
}

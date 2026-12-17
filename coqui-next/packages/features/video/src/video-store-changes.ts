import type { KeyValueStore, Subscribable } from '@coqui/contracts';

const storeListeners = new WeakMap<KeyValueStore, Set<() => void>>();

function listenersFor(store: KeyValueStore): Set<() => void> {
  let set = storeListeners.get(store);
  if (set === undefined) {
    set = new Set();
    storeListeners.set(store, set);
  }
  return set;
}

/** Broadcast subscribable firing after a mutation in `feature_video`'s `store`. */
export function videoStoreChanges(store: KeyValueStore): Subscribable<void> {
  return {
    subscribe(listener: () => void): () => void {
      const set = listenersFor(store);
      set.add(listener);
      return () => {
        set.delete(listener);
      };
    },
  };
}

/** Notifies listeners of `videoStoreChanges` for `store`, if any. */
export function notifyVideoStoreChanged(store: KeyValueStore): void {
  const set = storeListeners.get(store);
  if (set === undefined || set.size === 0) return;
  for (const listener of [...set]) {
    listener();
  }
}

import type { ProgressStore, Subscribable, TownSnapshot } from "@coqui/contracts";
import { useCallback, useSyncExternalStore } from "react";
import { useProgressStore, useTownEngine } from "./provider.tsx";

export type UiSelection = string | number | boolean | null | undefined;

function useSignalSelection<Signal, Selection extends UiSelection>(
  changes: Subscribable<Signal>,
  read: () => Selection,
): Selection {
  const subscribe = useCallback(
    (onStoreChange: () => void) => changes.subscribe(onStoreChange),
    [changes],
  );
  return useSyncExternalStore(subscribe, read, read);
}

/** Selects one UI value from the current progress store. */
export function useProgressSelector<Selection extends UiSelection>(
  select: (store: ProgressStore) => Selection,
): Selection {
  const store = useProgressStore();
  return useSignalSelection(store.changes, () => select(store));
}

/** Selects one UI value from the current world snapshot. */
export function useWorldSelector<Selection extends UiSelection>(
  select: (snapshot: TownSnapshot) => Selection,
): Selection {
  const engine = useTownEngine();
  return useSignalSelection(engine.changes, () => select(engine.state));
}

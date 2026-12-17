import type { KeyValueStore } from '@coqui/contracts';
import type { CoquiStorage } from '@coqui/platform';

import type { AppTownEngine } from './town-engine.ts';
import { TOWN_SAVE_KEY } from './town-engine.ts';
import { TOWN_PREFS_STORAGE_SPACE, townPackStorageSpace } from './town-packs.ts';
import type { GatedStore, WriteGate } from './write-gate.ts';

/**
 * `storageSpace(name)` for the features: one store per name, every write behind the run's gate.
 * The names are the ones the Flutter app's features ask for (`biblioteca`, `leer`, `yo`, `video`,
 * `review`, `speak`, `hablaprueba`, `feature_check`, `town`). `town` is the active pack's own Town
 * space, and a write of its save goes through the Town engine, which owns that record.
 */
export function createStorageSpaces(
  storage: CoquiStorage,
  gate: WriteGate,
  packCode: string,
  engine: AppTownEngine,
): (name: string) => KeyValueStore {
  const spaces = new Map<string, KeyValueStore>();
  const townSpace = (): KeyValueStore => {
    const store: GatedStore = gate.wrap(storage.space(townPackStorageSpace(packCode)));
    return {
      read: (key) => store.read(key),
      write: (key, value) =>
        key === TOWN_SAVE_KEY ? engine.writeExternalSave(value) : store.write(key, value),
    };
  };
  return (name) => {
    let space = spaces.get(name);
    if (space === undefined) {
      space = name === TOWN_PREFS_STORAGE_SPACE ? townSpace() : gate.wrap(storage.space(name));
      spaces.set(name, space);
    }
    return space;
  };
}

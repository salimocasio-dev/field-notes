import type { CharacterAppearance, TownSave } from '@coqui/contracts';
import { characterAppearanceToJson } from '@coqui/contracts';

import { jsonEqual } from './json-equal.ts';

// town_runtime.dart: what an outside write changes in the record it was built from.

const LIFE_STAGE = 'lifeStage';
const MOVED_OUT = 'movedOut';
const A1_STAGE = 'a1Stage';
const STAGE_KEYS: readonly string[] = [LIFE_STAGE, MOVED_OUT, A1_STAGE];
/** Where the world engine keeps the Family House's place, when it plays the house. */
const FAMILY_HOUSE_FLAG = 'quest.family_house';

/**
 * Whether the world engine owns the world flag `key`; every other flag is its feature's. The
 * Family House's flag is the engine's only when the engine plays the house.
 */
export function isEngineOwnedFlag(key: string, familyHouse = false): boolean {
  return (
    key.startsWith('world.') ||
    STAGE_KEYS.includes(key) ||
    (familyHouse && key === FAMILY_HOUSE_FLAG)
  );
}

export interface ExternalChange {
  readonly set: Readonly<Record<string, unknown>>;
  readonly removed: ReadonlySet<string>;
  readonly appearance: CharacterAppearance | null;
  readonly place: { readonly building: string; readonly room: string | null } | null;
}

/** Whether it sets the life stage or moved-out. */
export function isMove(change: ExternalChange): boolean {
  return [LIFE_STAGE, MOVED_OUT].some(
    (key) => Object.hasOwn(change.set, key) || change.removed.has(key),
  );
}

/** The change `parsed` makes to `base`. Pure. */
export function changeOf(
  parsed: TownSave,
  base: TownSave,
  wasCreated: boolean,
  familyHouse = false,
): ExternalChange {
  // The engine alone computes a1Stage once the character exists; growing up is one way, so a late
  // room save built on an older snapshot must not undo it.
  const movedOut =
    base.worldFlags[MOVED_OUT] === true || base.worldFlags[LIFE_STAGE] === 'a2_adult';
  const stageKeys = [
    ...(wasCreated && movedOut ? [] : [LIFE_STAGE, MOVED_OUT]),
    ...(wasCreated ? [] : [A1_STAGE]),
  ];
  const owned = (key: string): boolean =>
    stageKeys.includes(key) || (!isEngineOwnedFlag(key, familyHouse) && !STAGE_KEYS.includes(key));
  const set: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(parsed.worldFlags)) {
    if (!owned(key)) continue;
    if (!Object.hasOwn(base.worldFlags, key) || !jsonEqual(base.worldFlags[key], value)) {
      set[key] = value;
    }
  }
  const removed = new Set(
    Object.keys(base.worldFlags).filter(
      (key) => owned(key) && !Object.hasOwn(parsed.worldFlags, key),
    ),
  );
  const sameAppearance = jsonEqual(
    characterAppearanceToJson(parsed.appearance),
    characterAppearanceToJson(base.appearance),
  );
  const samePlace =
    parsed.currentBuildingId === base.currentBuildingId &&
    parsed.currentRoomId === base.currentRoomId;
  return {
    set,
    removed,
    appearance: sameAppearance ? null : parsed.appearance,
    place: samePlace ? null : { building: parsed.currentBuildingId, room: parsed.currentRoomId },
  };
}

/** `record` with only `change` applied. Pure. */
export function withChange(record: TownSave, change: ExternalChange): TownSave {
  const flags = Object.fromEntries(
    Object.entries(record.worldFlags).filter(([key]) => !change.removed.has(key)),
  );
  return {
    ...record,
    currentBuildingId: change.place?.building ?? record.currentBuildingId,
    currentRoomId: change.place === null ? record.currentRoomId : change.place.room,
    appearance: change.appearance ?? record.appearance,
    worldFlags: { ...flags, ...change.set },
  };
}

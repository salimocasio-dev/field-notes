import {
  parseTownSave,
  townFirstQuestTipsKey,
  townMapOpenKey,
  townQuietModeKey,
  townSaveKey,
  townSaveToJson,
  type CefrLevel,
  type CharacterAppearance,
  type Clock,
  type KeyValueStore,
  type TownEngine,
  type TownLifeStage,
  type TownSave,
} from '@coqui/contracts';
import {
  decodeLegacyTownSave,
  resolveSceneIdForSave,
} from '@coqui/town-scenes';
import {
  DEFAULT_KID_APPEARANCE,
  isAdultBodyId,
  normalizePlayerAppearance,
} from './creator-catalog.ts';

export const TOWN_STORAGE_SPACE = 'town';
export const TOWN_SAVE_KEY = 'town_save';
export const TOWN_QUIET_MODE_KEY = 'town_quiet_mode';
export const TOWN_MAP_OPEN_KEY = 'town_map_open';
export const TOWN_TIPS_KEY = 'town_first_quest_tips';

export const CHARACTER_CREATED_FLAG = 'characterCreated';
export const LIFE_STAGE_FLAG = 'lifeStage';
export const LIFE_STAGE_KID: TownLifeStage = 'a1_kid';
export const LIFE_STAGE_ADULT: TownLifeStage = 'a2_adult';
export const MOVED_OUT_FLAG = 'movedOut';
export const A1_STAGE_FLAG = 'a1Stage';

export interface FirstQuestTipsState {
  readonly disabled: boolean;
  readonly seenSteps: readonly string[];
}

const DEFAULT_TIPS_STATE: FirstQuestTipsState = Object.freeze({
  disabled: false,
  seenSteps: [],
});

const CEFR_RANK: Readonly<Record<CefrLevel, number>> = {
  a1: 0,
  a2: 1,
  b1: 2,
  b2: 3,
};

/**
 * Resolves the scoped Town `KeyValueStore`. Uses `storageSpace('town')` when provided by the
 * shell, otherwise builds a prefixed adapter over `fallbackStore` using `@coqui/contracts` keys.
 */
export function resolveTownStore(
  storageSpace: KeyValueStore | undefined,
  fallbackStore: KeyValueStore,
  packCode: string,
): KeyValueStore {
  if (storageSpace !== undefined) return storageSpace;
  const mapKey = (key: string): string => {
    switch (key) {
      case TOWN_SAVE_KEY:
        return townSaveKey(packCode);
      case TOWN_QUIET_MODE_KEY:
        return townQuietModeKey(packCode);
      case TOWN_MAP_OPEN_KEY:
        return townMapOpenKey(packCode);
      case TOWN_TIPS_KEY:
        return townFirstQuestTipsKey(packCode);
      default:
        return `coqui.town_${packCode}.${key}`;
    }
  };
  return {
    read(key: string): string | null {
      return fallbackStore.read(mapKey(key));
    },
    write(key: string, value: string): Promise<void> {
      return fallbackStore.write(mapKey(key), value);
    },
  };
}

function normalizeLegacyWorldFlags(flags: Readonly<Record<string, unknown>>): Record<string, unknown> {
  const merged: Record<string, unknown> = { ...flags };
  if (merged[CHARACTER_CREATED_FLAG] === undefined && merged['character_created'] === true) {
    merged[CHARACTER_CREATED_FLAG] = true;
  }
  if (merged[LIFE_STAGE_FLAG] === undefined && typeof merged['life_stage'] === 'string') {
    merged[LIFE_STAGE_FLAG] = merged['life_stage'];
  }
  if (merged[MOVED_OUT_FLAG] === undefined && merged['moved_out'] === true) {
    merged[MOVED_OUT_FLAG] = true;
  }
  if (merged[A1_STAGE_FLAG] === undefined && typeof merged['a1_stage'] === 'string') {
    merged[A1_STAGE_FLAG] = merged['a1_stage'];
  }
  return merged;
}

export function readTownSave(store: KeyValueStore): TownSave | null {
  const raw = store.read(TOWN_SAVE_KEY);
  if (raw === null || raw === '') return null;
  try {
    const decoded: unknown = JSON.parse(raw);
    const parsed = parseTownSave(decoded);
    const migrated = decodeLegacyTownSave(parsed);
    const resolved = resolveSceneIdForSave(migrated);
    return {
      ...migrated,
      currentBuildingId: resolved.buildingId,
      currentRoomId: resolved.redirectedFromRetired ? resolved.sceneId : migrated.currentRoomId,
      worldFlags: normalizeLegacyWorldFlags(migrated.worldFlags),
    };
  } catch {
    return null;
  }
}

export function hasCreatedCharacter(save: TownSave | null): boolean {
  if (save === null) return false;
  return (
    save.worldFlags[CHARACTER_CREATED_FLAG] === true ||
    save.worldFlags['character_created'] === true
  );
}

export function lifeStageOf(
  save: TownSave | null,
  fallbackLevel: CefrLevel = 'a1',
): TownLifeStage {
  const explicit = save?.worldFlags[LIFE_STAGE_FLAG] ?? save?.worldFlags['life_stage'];
  if (
    explicit === LIFE_STAGE_ADULT ||
    save?.worldFlags[MOVED_OUT_FLAG] === true ||
    save?.worldFlags['moved_out'] === true
  ) {
    return LIFE_STAGE_ADULT;
  }
  if (explicit === LIFE_STAGE_KID) return LIFE_STAGE_KID;
  return CEFR_RANK[fallbackLevel] >= CEFR_RANK.a2 ? LIFE_STAGE_ADULT : LIFE_STAGE_KID;
}

export function hasMovedOut(save: TownSave | null): boolean {
  if (save === null) return false;
  return (
    save.worldFlags[MOVED_OUT_FLAG] === true ||
    save.worldFlags['moved_out'] === true ||
    save.worldFlags[LIFE_STAGE_FLAG] === LIFE_STAGE_ADULT ||
    save.worldFlags['life_stage'] === LIFE_STAGE_ADULT
  );
}

export function readQuietMode(store: KeyValueStore): boolean | null {
  const raw = store.read(TOWN_QUIET_MODE_KEY);
  if (raw === 'true') return true;
  if (raw === 'false') return false;
  return null;
}

export function persistQuietMode(store: KeyValueStore, enabled: boolean): Promise<void> {
  return store.write(TOWN_QUIET_MODE_KEY, enabled ? 'true' : 'false');
}

export function isMapOpen(store: KeyValueStore): boolean {
  return store.read(TOWN_MAP_OPEN_KEY) === 'true';
}

export async function persistMapOpen(store: KeyValueStore, open: boolean): Promise<void> {
  try {
    await store.write(TOWN_MAP_OPEN_KEY, open ? 'true' : 'false');
  } catch {
    // Navigation keeps working if storage fails.
  }
}

export function readTipsState(store: KeyValueStore): FirstQuestTipsState {
  const raw = store.read(TOWN_TIPS_KEY);
  if (raw === null || raw === '') return DEFAULT_TIPS_STATE;
  if (raw === 'off' || raw === 'false') {
    return { disabled: true, seenSteps: [] };
  }
  try {
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== 'object' || parsed === null) return DEFAULT_TIPS_STATE;
    const record = parsed as Readonly<Record<string, unknown>>;
    const disabled = record['disabled'] === true;
    const rawSeen = record['seenSteps'];
    const seenSteps = Array.isArray(rawSeen)
      ? rawSeen.filter((entry): entry is string => typeof entry === 'string')
      : [];
    return { disabled, seenSteps };
  } catch {
    return DEFAULT_TIPS_STATE;
  }
}

export async function persistTipsState(
  store: KeyValueStore,
  state: FirstQuestTipsState,
): Promise<void> {
  try {
    await store.write(TOWN_TIPS_KEY, JSON.stringify(state));
  } catch {
    // Gameplay keeps working if storage fails.
  }
}

function defaultSave(clock: Clock): TownSave {
  const dt = new Date(clock.nowMs());
  const year = String(dt.getUTCFullYear());
  const month = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const day = String(dt.getUTCDate()).padStart(2, '0');
  return {
    schemaVersion: 1,
    townDay: 1,
    timeBlock: 'morning',
    currentBuildingId: 'home',
    currentRoomId: 'home_living',
    money: 20,
    slumpLevel: 0,
    ownedHomeItems: [],
    activePlans: [],
    appearance: DEFAULT_KID_APPEARANCE,
    dialogueCooldowns: {},
    worldFlags: {},
    normalDailyNeedTarget: 3,
    lastRealDayUtc: `${year}-${month}-${day}`,
  };
}

export interface ExternalSaveTownEngine {
  writeExternalSave(value: string): Promise<void>;
}

export function supportsExternalSaveWrite(
  engine: TownEngine,
): engine is TownEngine & ExternalSaveTownEngine {
  return typeof Reflect.get(engine, 'writeExternalSave') === 'function';
}

async function writeSaveRecord(
  store: KeyValueStore,
  updated: TownSave,
  engine?: TownEngine,
): Promise<void> {
  const encoded = JSON.stringify(townSaveToJson(updated));
  if (engine !== undefined && supportsExternalSaveWrite(engine)) {
    await engine.writeExternalSave(encoded);
    return;
  }
  engine?.loadSave(updated);
  await store.write(TOWN_SAVE_KEY, encoded);
}

export interface PersistAppearanceInput {
  readonly store: KeyValueStore;
  readonly appearance: CharacterAppearance;
  readonly engine?: TownEngine;
  readonly clock: Clock;
  readonly lifeStage?: TownLifeStage;
  readonly movedOut?: boolean;
  readonly a1Stage?: string;
  readonly currentBuildingId?: string;
  readonly currentRoomId?: string | null;
}

export async function persistAppearance(input: PersistAppearanceInput): Promise<TownSave> {
  const {
    store,
    appearance,
    engine,
    clock,
    lifeStage,
    movedOut,
    a1Stage,
    currentBuildingId,
    currentRoomId,
  } = input;
  const base = engine?.exportSave() ?? readTownSave(store) ?? defaultSave(clock);
  const resolvedLevel: CefrLevel =
    engine?.state.learnerLevel ?? (isAdultBodyId(appearance.bodyId) ? 'a2' : 'a1');
  const baseLifeStage: TownLifeStage | null =
    base.worldFlags[LIFE_STAGE_FLAG] === LIFE_STAGE_KID
      ? LIFE_STAGE_KID
      : base.worldFlags[LIFE_STAGE_FLAG] === LIFE_STAGE_ADULT
        ? LIFE_STAGE_ADULT
        : null;
  const baseMovedOut = base.worldFlags[MOVED_OUT_FLAG];
  const effectiveLifeStage: TownLifeStage =
    lifeStage ??
    baseLifeStage ??
    (baseMovedOut === true || CEFR_RANK[resolvedLevel] >= CEFR_RANK.a2
      ? LIFE_STAGE_ADULT
      : LIFE_STAGE_KID);
  const effectiveMovedOut =
    movedOut ??
    (typeof baseMovedOut === 'boolean' ? baseMovedOut : effectiveLifeStage === LIFE_STAGE_ADULT);

  const mergedFlags: Record<string, unknown> = {
    ...base.worldFlags,
    [CHARACTER_CREATED_FLAG]: true,
    [LIFE_STAGE_FLAG]: effectiveLifeStage,
    [MOVED_OUT_FLAG]: effectiveMovedOut,
  };
  if (a1Stage !== undefined) {
    mergedFlags[A1_STAGE_FLAG] = a1Stage;
  } else if (effectiveLifeStage === LIFE_STAGE_KID && mergedFlags[A1_STAGE_FLAG] === undefined) {
    mergedFlags[A1_STAGE_FLAG] = 'a1_1';
  }

  const updated: TownSave = {
    ...base,
    currentBuildingId: currentBuildingId ?? base.currentBuildingId,
    currentRoomId: currentRoomId === undefined ? base.currentRoomId : currentRoomId,
    appearance: normalizePlayerAppearance(appearance),
    worldFlags: mergedFlags,
  };
  await writeSaveRecord(store, updated, engine);
  return engine?.exportSave() ?? updated;
}

export async function persistWorldFlags(input: {
  readonly store: KeyValueStore;
  readonly worldFlags: Readonly<Record<string, unknown>>;
  readonly engine?: TownEngine;
  readonly clock: Clock;
}): Promise<TownSave> {
  const { store, worldFlags, engine, clock } = input;
  const base = engine?.exportSave() ?? readTownSave(store) ?? defaultSave(clock);
  const updated: TownSave = {
    ...base,
    worldFlags: {
      ...base.worldFlags,
      ...worldFlags,
    },
  };
  await writeSaveRecord(store, updated, engine);
  return engine?.exportSave() ?? updated;
}

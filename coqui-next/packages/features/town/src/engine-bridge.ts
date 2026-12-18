import {
  buildingById,
  CEFR_LEVELS,
  needsSessionRecheck,
  townItemProgressKey,
  type CefrLevel,
  type CharacterAppearance,
  type ProgressStore,
  type TownActivePrompt,
  type TownEngine,
  type TownEvent,
  type TownNpc,
  type TownPack,
  type TownSave,
  type TownSnapshot,
} from '@coqui/contracts';
import {
  findCompanionNpc,
  isA1GraduationReady,
  isItemEligibleForSpeaking,
  shouldTriggerGrowUp,
  TownEconomyConfig,
  WRONG_ITEM_CONFIRM_OPTION_ID,
  WRONG_ITEM_RETRY_OPTION_ID,
  type A1StageExamHandoff,
  type FamilyHouseInput,
  type FamilyHouseView,
  type TownDailyState,
  type TownMoveOut,
} from '@coqui/world';
import {
  hasMovedOut,
  LIFE_STAGE_KID,
  lifeStageOf,
} from './save-store.ts';

export {
  extraFamilyHouseRoomTargets,
  familyHouseHighlightStageIds,
  familyHouseStageIdsForProp,
  readHouseScriptState,
  resolveFamilyHouseTargetInput,
  scriptedFamilyHouseNpcs,
  shortestFamilyHouseDoorPath,
  wasFamilyHouseSpeechAccepted,
  type FamilyHouseDoorHop,
  type FamilyHouseRoomTarget,
  type ScriptedFamilyHouseNpc,
} from './family-house-targets.ts';
export {
  isFamilyHouseRoomId,
  LocalFamilyHouseRunner,
  type LocalFamilyHouseDeps,
} from './local-family-house.ts';

export interface TownWorldCapabilities {
  readonly isA1KidMode?: boolean;
  readonly activeHomeBuildingId?: string;
  readonly a1ExamHandoff?: A1StageExamHandoff | null;
  readonly canMoveOut?: boolean;
  readonly familyHouse?: FamilyHouseView | null;
  readonly companionNpc?: TownNpc | null;
  readonly pendingA1ExtraIntroIds?: readonly string[];
  readonly dailyState?: TownDailyState;
  completeMoveOut?: (appearance?: CharacterAppearance) => TownMoveOut | null;
  dispatchFamilyHouse?: (cue: object, input: FamilyHouseInput) => boolean;
  setFamilyHouseSpeechAvailable?: (available: boolean) => void;
  commitFamilyHouseSleep?: (cue: object) => TownEvent | null;
  startA1DuePrompt?: (speakerId?: string, includeSessionRecheck?: boolean) => TownActivePrompt | null;
  startA1ExtraIntroPrompt?: (speakerId?: string, maxBatchSize?: number) => TownActivePrompt | null;
  confirmWrongSpokenItem?: () => TownEvent;
  retrySpeakingPrompt?: () => TownEvent;
  priceOf?: (itemId: string) => number;
  isItemUnlocked?: (itemId: string) => boolean;
}

/**
 * Reads optional world-engine capabilities structurally without relying on `instanceof`.
 * Works with `TownWorldEngine`, `AppTownEngine` wrappers, or any custom `TownEngine`.
 */
export function worldCapabilitiesOf(engine: TownEngine): TownWorldCapabilities {
  return engine as TownEngine & TownWorldCapabilities;
}

function hasMethod(target: object, key: string): boolean {
  return typeof Reflect.get(target, key) === 'function';
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function stringArray(value: unknown): readonly string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : [];
}

export function supportsNativeFamilyHouse(
  engine: TownEngine,
): engine is TownEngine & {
  readonly familyHouse: FamilyHouseView | null;
  dispatchFamilyHouse(cue: object, input: FamilyHouseInput): boolean;
  setFamilyHouseSpeechAvailable(available: boolean): void;
  commitFamilyHouseSleep(cue: object): TownEvent | null;
} {
  return (
    'familyHouse' in engine &&
    hasMethod(engine, 'dispatchFamilyHouse') &&
    hasMethod(engine, 'setFamilyHouseSpeechAvailable') &&
    hasMethod(engine, 'commitFamilyHouseSleep')
  );
}

export function resolveIsA1KidMode(
  engine: TownEngine,
  saved: TownSave,
  snapshot: TownSnapshot,
): boolean {
  const caps = worldCapabilitiesOf(engine);
  if (typeof caps.isA1KidMode === 'boolean') return caps.isA1KidMode;
  return lifeStageOf(saved, snapshot.learnerLevel) === LIFE_STAGE_KID && !hasMovedOut(saved);
}

export function resolveActiveHomeBuildingId(
  engine: TownEngine,
  pack: TownPack,
  saved: TownSave,
  a1Done: boolean,
): string {
  const caps = worldCapabilitiesOf(engine);
  if (typeof caps.activeHomeBuildingId === 'string' && caps.activeHomeBuildingId !== '') {
    return caps.activeHomeBuildingId;
  }
  const movedOut = hasMovedOut(saved) || a1Done;
  const familyHouse = buildingById(pack.layout, 'family_house');
  if (!movedOut && familyHouse?.lockedUntilLevel === 'a1') return 'family_house';
  if (buildingById(pack.layout, 'home') !== null) return 'home';
  return pack.layout.buildings[0]?.id ?? 'home';
}

export function resolveA1ExamHandoff(
  engine: TownEngine,
  pack: TownPack,
  progress: ProgressStore,
  snapshot: TownSnapshot,
  saved: TownSave,
  a1Done: boolean,
): A1StageExamHandoff | null {
  const caps = worldCapabilitiesOf(engine);
  if (caps.a1ExamHandoff !== undefined) return caps.a1ExamHandoff;
  if (snapshot.learnerLevel !== 'a1' || hasMovedOut(saved) || a1Done) return null;
  return isA1GraduationReady(pack, progress)
    ? { kind: 'stageExam', stage: 'a1', format: 'dele' }
    : null;
}

export function resolveCanMoveOut(
  engine: TownEngine,
  progress: ProgressStore,
  snapshot: TownSnapshot,
  saved: TownSave,
  growUpHandledInSession: boolean,
): boolean {
  const caps = worldCapabilitiesOf(engine);
  if (typeof caps.canMoveOut === 'boolean') return caps.canMoveOut;
  return shouldTriggerGrowUp(
    { learnerLevel: snapshot.learnerLevel },
    progress,
    saved,
    growUpHandledInSession,
  );
}

export function resolveCompanionNpc(engine: TownEngine, pack: TownPack): TownNpc | null {
  const caps = worldCapabilitiesOf(engine);
  if (caps.companionNpc !== undefined) return caps.companionNpc;
  return findCompanionNpc(pack);
}

const DEFAULT_ECONOMY = new TownEconomyConfig();

/**
 * Reads the engine's authoritative daily shop stock directly from `dailyState` or from
 * `saved.worldFlags['world.dailyState']` without rerolling randomized stock during UI derivation.
 */
export function resolveShopCatalogIds(
  engine: TownEngine,
  saved: TownSave,
  snapshot: TownSnapshot,
): readonly string[] {
  const caps = worldCapabilitiesOf(engine);
  if (caps.dailyState !== undefined) {
    return caps.dailyState.shopStock[snapshot.currentBuildingId] ?? [];
  }
  const rawDaily = saved.worldFlags['world.dailyState'];
  if (isRecord(rawDaily) && isRecord(rawDaily['shopStock'])) {
    return stringArray(rawDaily['shopStock'][snapshot.currentBuildingId]);
  }
  return [];
}

export function resolveItemPrice(engine: TownEngine, itemId: string): number {
  const caps = worldCapabilitiesOf(engine);
  if (typeof caps.priceOf === 'function') return caps.priceOf(itemId);
  return DEFAULT_ECONOMY.priceFor(itemId);
}

const CEFR_ORDER: Readonly<Record<CefrLevel, number>> = {
  a1: 0,
  a2: 1,
  b1: 2,
  b2: 3,
};

export function resolveIsItemUnlocked(
  engine: TownEngine,
  pack: TownPack,
  snapshot: TownSnapshot,
  itemId: string,
): boolean {
  const caps = worldCapabilitiesOf(engine);
  if (typeof caps.isItemUnlocked === 'function') return caps.isItemUnlocked(itemId);
  const item = pack.items[itemId];
  if (item === undefined) return false;
  return (
    CEFR_LEVELS.includes(item.level) &&
    CEFR_ORDER[item.level] <= CEFR_ORDER[snapshot.learnerLevel]
  );
}

export function confirmWrongItemOnEngine(engine: TownEngine): TownEvent {
  const caps = worldCapabilitiesOf(engine);
  if (typeof caps.confirmWrongSpokenItem === 'function') {
    return caps.confirmWrongSpokenItem();
  }
  if (engine.state.activePrompt?.kind === 'wrongItemConfirm') {
    return engine.dispatch({ type: 'submitListeningPick', itemId: WRONG_ITEM_CONFIRM_OPTION_ID });
  }
  return { type: 'townNoOpEvent', reason: 'no_wrong_item_confirm' };
}

export function retrySpeakingOnEngine(engine: TownEngine): TownEvent {
  const caps = worldCapabilitiesOf(engine);
  if (typeof caps.retrySpeakingPrompt === 'function') {
    return caps.retrySpeakingPrompt();
  }
  if (engine.state.activePrompt?.kind === 'wrongItemConfirm') {
    return engine.dispatch({ type: 'submitListeningPick', itemId: WRONG_ITEM_RETRY_OPTION_ID });
  }
  return { type: 'townNoOpEvent', reason: 'no_wrong_item_confirm' };
}

/**
 * Mirrors `TownEncounters.startA1DuePrompt` eligibility: returns true only when the engine exposes
 * `startA1DuePrompt` AND at least one unlocked A1 Town item needs a session recheck, is due for
 * ear, or (when not in quiet mode) is due and eligible for mouth.
 */
export function hasEligibleA1DueReview(
  engine: TownEngine,
  pack: TownPack,
  progress: ProgressStore,
  snapshot: TownSnapshot,
  nowMs: number,
): boolean {
  const caps = worldCapabilitiesOf(engine);
  if (typeof caps.startA1DuePrompt !== 'function') return false;
  const earDue = new Set(progress.due('ear', nowMs));
  const mouthDue = snapshot.quietMode ? null : new Set(progress.due('mouth', nowMs));
  for (const item of Object.values(pack.items)) {
    if (item.level !== 'a1' || !resolveIsItemUnlocked(engine, pack, snapshot, item.id)) continue;
    const key = townItemProgressKey(item);
    if (needsSessionRecheck(progress, key) || earDue.has(key)) return true;
    if (mouthDue !== null && mouthDue.has(key) && isItemEligibleForSpeaking(progress, item)) {
      return true;
    }
  }
  return false;
}

export function resolveAdultHomeDestination(pack: TownPack): {
  readonly buildingId: string;
  readonly roomId: string | null;
} {
  const home = buildingById(pack.layout, 'home');
  if (home !== null) {
    const entryRoom =
      home.entryRoomId !== '' && pack.rooms[home.entryRoomId]?.buildingId === 'home'
        ? home.entryRoomId
        : Object.values(pack.rooms).find((room) => room.buildingId === 'home')?.id ?? null;
    return { buildingId: 'home', roomId: entryRoom };
  }
  return { buildingId: 'home', roomId: 'home_living' };
}

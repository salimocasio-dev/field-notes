import type { NeedArea, TownSnapshot } from '@coqui/contracts';
import { isRecord } from './data';
import type { FamilyHouseSessionCheckpoint } from './family-house-session';
import type { TownKernelCheckpoint } from './kernel-checkpoint';
import type { Mulberry32Cursor } from './random-streams';
import type { WorldState, TownWorldEngineOptions } from './world-state';

export const TOWN_WORLD_CHECKPOINT_VERSION = 1 as const;

interface SnapshotCheckpoint extends Omit<TownSnapshot, 'buildingNeeds' | 'unlockedBuildingIds'> {
  readonly buildingNeeds: Readonly<Record<string, readonly NeedArea[]>>;
  readonly unlockedBuildingIds: readonly string[];
  readonly sharesActivePrompt: boolean;
}

interface WorldStateCheckpoint extends Readonly<Pick<WorldState,
  | 'normalDailyNeedTarget' | 'townDay' | 'timeBlock' | 'currentBuildingId' | 'currentRoomId' | 'money'
  | 'appearance' | 'slumpLevel' | 'lastRealDayUtc' | 'stopsCompletedInTownDay' | 'needsClearedToday'
  | 'newWordsMetToday' | 'newWordsMetYesterday' | 'savedWordCompletedToday' | 'bingeSurplus'
  | 'streakRecordedDayUtc' | 'quietMode' | 'lifeStage' | 'movedOutFlag' | 'growUpHandledInSession'
  | 'storedA1Stage' | 'companionPokeCycle' | 'a1ExtraIntroQueue' | 'armedBedTouchAreaId'
  | 'ownedHomeItems' | 'homeItemStates' | 'placedHomeItemSpots' | 'purchasedConsumables' | 'paidExpenses'
  | 'activePlans' | 'lastResolvedPlans' | 'nextPlanSeq' | 'externalWorldFlags' | 'activePrompt'
  | 'activeChallenge' | 'armedQuietBubbleOptionId' | 'dailyState' | 'lastSnapshotAtMs'
>> {
  readonly recurringPlanIds: readonly string[];
  readonly gradedPlanWordsToday: readonly string[];
  readonly externalLearningOutcomeIdsToday: readonly string[];
  readonly dialogueCooldowns: Readonly<Record<string, number>>;
  readonly snapshot: SnapshotCheckpoint;
}

/** Transient QA data for replay using the same injected world configuration. */
export interface TownWorldCheckpoint {
  readonly version: typeof TOWN_WORLD_CHECKPOINT_VERSION;
  readonly nowMs: number;
  /** Rehydrate a separate progress store from this export before restoring the engine. */
  readonly progressExport: string;
  readonly rng: Mulberry32Cursor;
  readonly kernel: TownKernelCheckpoint;
  readonly world: WorldStateCheckpoint;
  readonly activeChallengeConsumed: boolean;
  readonly familyHouse: FamilyHouseSessionCheckpoint | null;
}

/** Supply the same configuration, a matching clock and a separately rehydrated progress store. */
export type TownWorldCheckpointOptions = Omit<TownWorldEngineOptions, 'rng' | 'initialSave'>;

export function copyCheckpointData<T>(data: T): T {
  const json = JSON.stringify(data, (_key, value: unknown) => {
    if ((typeof value === 'number' && !Number.isFinite(value)) ||
        typeof value === 'function' || typeof value === 'symbol' ||
        (isRecord(value) && Object.getPrototypeOf(value) !== Object.prototype &&
          Object.getPrototypeOf(value) !== null)) {
      throw new TypeError('Town checkpoint contains a value that cannot be represented in JSON.');
    }
    return value;
  });
  return JSON.parse(json) as T;
}

/** Freeze the detached objects behind readonly views after hydration. */
function freezeView<T>(value: T): T {
  if (value !== null && typeof value === 'object') {
    for (const entry of Object.values(value)) freezeView(entry);
    Object.freeze(value);
  }
  return value;
}

function captureSnapshot(world: WorldState): SnapshotCheckpoint {
  const snapshot = world.snapshot;
  return {
    ...snapshot,
    buildingNeeds: Object.fromEntries(Object.entries(snapshot.buildingNeeds).map(([id, needs]) => [id, [...needs]])),
    unlockedBuildingIds: [...snapshot.unlockedBuildingIds],
    sharesActivePrompt: snapshot.activePrompt === world.activePrompt,
  };
}

export function captureWorldState(world: WorldState): WorldStateCheckpoint {
  return copyCheckpointData({
    normalDailyNeedTarget: world.normalDailyNeedTarget,
    townDay: world.townDay,
    timeBlock: world.timeBlock,
    currentBuildingId: world.currentBuildingId,
    currentRoomId: world.currentRoomId,
    money: world.money,
    appearance: world.appearance,
    slumpLevel: world.slumpLevel,
    lastRealDayUtc: world.lastRealDayUtc,
    stopsCompletedInTownDay: world.stopsCompletedInTownDay,
    needsClearedToday: world.needsClearedToday,
    newWordsMetToday: world.newWordsMetToday,
    newWordsMetYesterday: world.newWordsMetYesterday,
    savedWordCompletedToday: world.savedWordCompletedToday,
    bingeSurplus: world.bingeSurplus,
    streakRecordedDayUtc: world.streakRecordedDayUtc,
    quietMode: world.quietMode,
    lifeStage: world.lifeStage,
    movedOutFlag: world.movedOutFlag,
    growUpHandledInSession: world.growUpHandledInSession,
    storedA1Stage: world.storedA1Stage,
    companionPokeCycle: world.companionPokeCycle,
    a1ExtraIntroQueue: world.a1ExtraIntroQueue,
    armedBedTouchAreaId: world.armedBedTouchAreaId,
    ownedHomeItems: world.ownedHomeItems,
    homeItemStates: world.homeItemStates,
    placedHomeItemSpots: world.placedHomeItemSpots,
    purchasedConsumables: world.purchasedConsumables,
    paidExpenses: world.paidExpenses,
    activePlans: world.activePlans,
    recurringPlanIds: [...world.recurringPlanIds],
    gradedPlanWordsToday: [...world.gradedPlanWordsToday],
    externalLearningOutcomeIdsToday: [...world.externalLearningOutcomeIdsToday],
    lastResolvedPlans: world.lastResolvedPlans,
    nextPlanSeq: world.nextPlanSeq,
    externalWorldFlags: world.externalWorldFlags,
    activePrompt: world.activePrompt,
    activeChallenge: world.activeChallenge,
    armedQuietBubbleOptionId: world.armedQuietBubbleOptionId,
    dailyState: world.dailyState,
    lastSnapshotAtMs: world.lastSnapshotAtMs,
    dialogueCooldowns: world.dialogue.cooldowns,
    snapshot: captureSnapshot(world),
  });
}

export function restoreWorldState(world: WorldState, checkpoint: WorldStateCheckpoint): TownSnapshot {
  const state = copyCheckpointData(checkpoint);
  // WorldState initializes its required scalar fields and appearance in its constructor.
  world.townDay = state.townDay;
  world.timeBlock = state.timeBlock;
  world.currentRoomId = state.currentRoomId;
  world.slumpLevel = state.slumpLevel;
  world.stopsCompletedInTownDay = state.stopsCompletedInTownDay;
  world.needsClearedToday = state.needsClearedToday;
  world.newWordsMetToday = state.newWordsMetToday;
  world.newWordsMetYesterday = state.newWordsMetYesterday;
  world.savedWordCompletedToday = state.savedWordCompletedToday;
  world.bingeSurplus = state.bingeSurplus;
  world.streakRecordedDayUtc = state.streakRecordedDayUtc;
  world.lifeStage = state.lifeStage;
  world.movedOutFlag = state.movedOutFlag;
  world.growUpHandledInSession = state.growUpHandledInSession;
  world.storedA1Stage = state.storedA1Stage;
  world.companionPokeCycle = state.companionPokeCycle;
  world.a1ExtraIntroQueue = state.a1ExtraIntroQueue;
  world.armedBedTouchAreaId = state.armedBedTouchAreaId;
  world.ownedHomeItems = state.ownedHomeItems;
  world.homeItemStates = state.homeItemStates;
  world.placedHomeItemSpots = state.placedHomeItemSpots;
  world.purchasedConsumables = state.purchasedConsumables;
  world.paidExpenses = state.paidExpenses;
  world.activePlans = state.activePlans.map((plan) => freezeView(plan));
  world.recurringPlanIds = new Set(state.recurringPlanIds);
  world.gradedPlanWordsToday = new Set(state.gradedPlanWordsToday);
  world.externalLearningOutcomeIdsToday = new Set(state.externalLearningOutcomeIdsToday);
  world.lastResolvedPlans = state.lastResolvedPlans.map((plan) => freezeView(plan));
  world.nextPlanSeq = state.nextPlanSeq;
  world.externalWorldFlags = freezeView(state.externalWorldFlags);
  world.activePrompt = freezeView(state.activePrompt);
  world.activeChallenge = state.activeChallenge;
  world.armedQuietBubbleOptionId = state.armedQuietBubbleOptionId;
  world.dailyState = freezeView(state.dailyState);
  world.lastSnapshotAtMs = state.lastSnapshotAtMs;
  world.dialogue.setCooldowns(state.dialogueCooldowns);

  const { sharesActivePrompt, buildingNeeds, unlockedBuildingIds, ...snapshot } = state.snapshot;
  return freezeView({
    ...snapshot,
    activePrompt: sharesActivePrompt ? world.activePrompt : snapshot.activePrompt,
    buildingNeeds: Object.fromEntries(Object.entries(buildingNeeds).map(([id, needs]) => [id, new Set(needs)])),
    unlockedBuildingIds: new Set(unlockedBuildingIds),
  });
}

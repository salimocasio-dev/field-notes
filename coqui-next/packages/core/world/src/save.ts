import {
  buildingById, TOWN_SAVE_SCHEMA_VERSION, type TownSave,
} from '@coqui/contracts';
import { copyFlag, isRecord, strings } from './data';
import { DEFAULT_NORMAL_DAILY_NEED_TARGET, MAX_SLUMP_LEVEL, TownCalendar } from './daily';
import type { TownNavigation } from './navigation';
import { isLegacyKidSave, packSupportsA1KidMode } from './unlocks';
import { canonicalProgressKey, copyAppearance, type WorldState } from './world-state';

const jsonInt = (number: number): number => Number.isFinite(number) ? Math.trunc(number) : 0;

const RESERVED_FLAGS = new Set([
  'lifeStage', 'movedOut', 'a1Stage',
  ...[
    'homeItemStates', 'placedHomeItemSpots', 'purchasedConsumables', 'paidExpenses',
    'stopsCompletedInTownDay', 'needsClearedToday', 'newWordsMetToday', 'newWordsMetYesterday',
    'bingeSurplus', 'quietMode', 'recurringPlanIds', 'gradedPlanWordsToday',
    'savedWordCompletedToday', 'externalLearningOutcomeIdsToday', 'nextPlanSeq', 'dailyState',
  ].map((key) => `world.${key}`),
]);

function matchingRecord<T>(raw: unknown, parse: (value: unknown) => T | undefined): Record<string, T> {
  const entries: [string, T][] = [];
  if (isRecord(raw)) {
    for (const [key, value] of Object.entries(raw)) {
      const parsed = parse(value);
      if (parsed !== undefined) entries.push([key, parsed]);
    }
  }
  return Object.fromEntries(entries);
}

function stringLists(raw: unknown): Readonly<Record<string, readonly string[]>> {
  return Object.freeze(matchingRecord(raw,
    (value) => Array.isArray(value) ? Object.freeze(strings(value)) : undefined,
  ));
}

// town_save_codec.dart
export function exportTownSave(world: WorldState): TownSave {
  world.syncA1StageProgress();
  const sameDay = world.lastRealDayUtc === world.calendar.dayKey(world.clock.nowMs());
  const flags = {
    ...Object.fromEntries(Object.entries(world.effectiveWorldFlags(false)).map(
      ([key, value]) => [key, copyFlag(value)],
    )),
    'world.homeItemStates': { ...world.homeItemStates },
    'world.placedHomeItemSpots': { ...world.placedHomeItemSpots },
    'world.purchasedConsumables': { ...world.purchasedConsumables },
    'world.paidExpenses': [...world.paidExpenses],
    'world.stopsCompletedInTownDay': world.stopsCompletedInTownDay,
    'world.needsClearedToday': world.needsClearedToday,
    'world.newWordsMetToday': world.newWordsMetToday,
    'world.newWordsMetYesterday': world.newWordsMetYesterday,
    'world.bingeSurplus': world.bingeSurplus,
    'world.quietMode': world.quietMode,
    'world.recurringPlanIds': [...world.recurringPlanIds].sort(),
    'world.gradedPlanWordsToday': [...world.gradedPlanWordsToday].sort(),
    'world.savedWordCompletedToday': sameDay && world.savedWordCompletedToday,
    'world.externalLearningOutcomeIdsToday': sameDay ? [...world.externalLearningOutcomeIdsToday].sort() : [],
    'world.nextPlanSeq': world.nextPlanSeq,
    'world.dailyState': world.dailyState,
  };
  return {
    schemaVersion: TOWN_SAVE_SCHEMA_VERSION, townDay: world.townDay, timeBlock: world.timeBlock,
    currentBuildingId: world.currentBuildingId, currentRoomId: world.currentRoomId, money: world.money,
    slumpLevel: world.slumpLevel, ownedHomeItems: [...world.ownedHomeItems], activePlans: [...world.activePlans],
    appearance: world.appearance, dialogueCooldowns: world.dialogue.cooldowns, worldFlags: flags,
    normalDailyNeedTarget: world.normalDailyNeedTarget, lastRealDayUtc: world.lastRealDayUtc,
  };
}

export function loadTownSave(world: WorldState, navigation: TownNavigation, save: TownSave, emit: boolean): void {
  if (save.schemaVersion !== TOWN_SAVE_SCHEMA_VERSION) {
    throw new TypeError(`Unsupported TownSave schemaVersion: ${String(save.schemaVersion)}`);
  }
  TownCalendar.parseDayKey(save.lastRealDayUtc);
  const flags = save.worldFlags;
  const value = (key: string): unknown => flags[`world.${key}`];
  const number = (key: string): number => {
    const raw = value(key);
    return typeof raw === 'number' ? jsonInt(raw) : 0;
  };
  const hasWorldFlags = Object.keys(flags).some((key) => key.startsWith('world.'));
  const rawLifeStage = flags['lifeStage'];
  const rawMovedOut = flags['movedOut'];
  const supportsKid = packSupportsA1KidMode(world.pack);
  const savedKid = rawLifeStage === 'a1_kid' || isLegacyKidSave(save);
  const completedMoveInSession = world.growUpHandledInSession;
  // A restored adult save is just as final as a move completed in this
  // session. An A2 level alone can still have a pending kid send-off.
  const savedAdult = rawLifeStage === 'a2_adult' || rawMovedOut === true;
  const legacyAdult = !savedKid && rawLifeStage == null && rawMovedOut == null &&
    supportsKid && save.currentBuildingId === 'home' && hasWorldFlags;
  if (savedAdult || legacyAdult) world.growUpHandledInSession = true;
  if (world.growUpHandledInSession ||
      (!savedKid && world.learnerLevel !== 'a1')) {
    world.lifeStage = 'a2_adult';
    world.movedOutFlag = true;
  } else if (savedKid || supportsKid) {
    world.lifeStage = 'a1_kid';
    world.movedOutFlag = false;
  } else {
    world.lifeStage = null;
    world.movedOutFlag = null;
  }

  const stage = flags['a1Stage'];
  world.storedA1Stage = typeof stage === 'string' && stage.trim() !== '' ? stage.trim() : null;
  world.externalWorldFlags = Object.fromEntries(Object.entries(flags).filter(
    ([key]) => !RESERVED_FLAGS.has(key),
  ).map(([key, value]) => [key, copyFlag(value)]));
  world.a1ExtraIntroQueue = [];
  world.companionPokeCycle = 0;
  world.armedBedTouchAreaId = null;
  world.townDay = Math.max(1, save.townDay);
  world.timeBlock = save.timeBlock;
  const { layout, rooms } = world.pack;
  const staleKidLocation = completedMoveInSession && !savedAdult && !legacyAdult;
  world.currentBuildingId = staleKidLocation || (layout.buildings.length > 0 && buildingById(layout, save.currentBuildingId) === null)
    ? world.activeHomeBuildingId : save.currentBuildingId;
  const entryRoomId = world.entryRoom(world.currentBuildingId);
  const candidateRoom = save.currentRoomId ?? entryRoomId;
  world.currentRoomId = Object.keys(rooms).length > 0 &&
    (candidateRoom === null || rooms[candidateRoom]?.buildingId !== world.currentBuildingId)
    ? entryRoomId : candidateRoom;
  world.money = Math.max(0, save.money);
  world.slumpLevel = Math.min(MAX_SLUMP_LEVEL, Math.max(0, save.slumpLevel));
  world.ownedHomeItems = [...save.ownedHomeItems];
  world.activePlans = save.activePlans.map((plan) => Object.freeze({ ...plan }));
  if (!staleKidLocation) world.appearance = copyAppearance(save.appearance);
  world.dialogue.setCooldowns(save.dialogueCooldowns);
  world.normalDailyNeedTarget = save.normalDailyNeedTarget > 0
    ? save.normalDailyNeedTarget : DEFAULT_NORMAL_DAILY_NEED_TARGET;
  world.lastRealDayUtc = save.lastRealDayUtc;
  // Loading can backfill the streak into a fresh progress store. Its day write is idempotent.
  world.streakRecordedDayUtc = null;
  world.clearPrompt();
  world.lastResolvedPlans = [];

  world.homeItemStates = matchingRecord(value('homeItemStates'),
    (raw) => typeof raw === 'boolean' ? raw : undefined);
  for (const id of world.ownedHomeItems) {
    if (!Object.hasOwn(world.homeItemStates, id)) {
      Object.defineProperty(world.homeItemStates, id, { value: false, writable: true, enumerable: true });
    }
  }
  world.placedHomeItemSpots = matchingRecord(value('placedHomeItemSpots'),
    (raw) => typeof raw === 'string' ? raw : undefined);
  world.purchasedConsumables = matchingRecord(value('purchasedConsumables'),
    (raw) => typeof raw === 'number' ? jsonInt(raw) : undefined);
  world.paidExpenses = strings(value('paidExpenses'));
  world.stopsCompletedInTownDay = number('stopsCompletedInTownDay');
  world.needsClearedToday = number('needsClearedToday');
  world.newWordsMetToday = number('newWordsMetToday');
  world.newWordsMetYesterday = number('newWordsMetYesterday');
  world.bingeSurplus = number('bingeSurplus');
  world.quietMode = value('quietMode') === true;
  world.recurringPlanIds = new Set(strings(value('recurringPlanIds')).filter((id) => id !== ''));
  world.gradedPlanWordsToday = new Set(strings(value('gradedPlanWordsToday')).filter((id) => id !== '').map(
    (id) => canonicalProgressKey(world.progress, world.pack, id),
  ));
  world.nextPlanSeq = number('nextPlanSeq');
  const sameDay = save.lastRealDayUtc === world.calendar.dayKey(world.clock.nowMs());
  world.savedWordCompletedToday = sameDay && value('savedWordCompletedToday') === true;
  world.externalLearningOutcomeIdsToday = new Set(
    sameDay ? strings(value('externalLearningOutcomeIdsToday')).filter((id) => id.trim() !== '') : [],
  );

  const daily = value('dailyState');
  if (isRecord(daily)) {
    world.dailyState = Object.freeze({
      weather: typeof daily['weather'] === 'string' ? daily['weather'] : 'sunny',
      shopStock: stringLists(daily['shopStock']), npcPresence: stringLists(daily['npcPresence']),
    });
  } else {
    world.refreshDailyWorld();
  }
  navigation.syncClock({ emit, forceEmit: emit });
  world.recordStreakDayIfMet();
}

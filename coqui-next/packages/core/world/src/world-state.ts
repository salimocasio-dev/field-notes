import {
  buildingById, addedWordKey, findAddedWord, isMet, makeCharacterAppearance, markMet, recordStreakDay,
  townItemProgressKey, type CefrLevel, type CharacterAppearance, type Clock, type NeedArea,
  type ProgressStore, type Rng, type Skill, type Subscribable, type TownActivePrompt,
  type TownCommand, type TownEvent, type TownItem, type TownLifeStage, type TownPack, type TownPlan,
  type TownRoomLayout, type TownSave, type TownSnapshot, type TownTimeBlock,
} from '@coqui/contracts';
import {
  bingeNewWordThreshold, DEFAULT_NORMAL_DAILY_NEED_TARGET, evaluateNeeds, refreshDailyState,
  slumpTierForLevel, TownCalendar, TownEconomyConfig,
  type TownDailyState, type TownEconomyOptions, type TownNeedReport,
} from './daily';
import {
  buildingUnlocked, computeUnlockedA1Stages, computeUnlockedSituations, extractA1Stages,
  findCompanionNpc, isItemEligibleForSpeaking, itemUnlocked, packSupportsA1KidMode,
  resolveLearnerLevel, roomCast,
} from './unlocks';
import type { FamilyHouseOptions } from './family-house-session';
import { DialogueSelector } from './dialogue';
import { equalValues, ownValue } from './data';
import { restoreWorldState, type TownWorldCheckpoint } from './world-checkpoint';
import { TownInteractionConfig, type TownInteractionOptions } from './interaction';

export type DayAdvanced = Extract<TownEvent, { type: 'townDayAdvancedEvent' }>;
export type PlanResolved = Extract<TownEvent, { type: 'townPlanResolvedEvent' }>;
export type Command<T extends TownCommand['type']> = Extract<TownCommand, { type: T }>;

export const noOp = (reason: string): TownEvent => ({ type: 'townNoOpEvent', reason });
export const inventoryChanged = (
  itemId: string, money: number, placed = false, spotId: string | null = null,
): TownEvent => ({ type: 'townInventoryChangedEvent', itemId, money, placed, spotId });

class Channel<T> implements Subscribable<T> {
  #listeners = new Set<(value: T) => void>();
  #closed = false;

  subscribe(listener: (value: T) => void): () => void {
    if (this.#closed) return () => undefined;
    const subscription = (value: T): void => { listener(value); };
    this.#listeners.add(subscription);
    return () => { this.#listeners.delete(subscription); };
  }

  emit(value: T): void {
    for (const listener of [...this.#listeners]) {
      void Promise.resolve().then(() => {
        if (this.#listeners.has(listener)) listener(value);
      });
    }
  }

  close(): void {
    this.#closed = true;
    void Promise.resolve().then(() => { this.#listeners.clear(); });
  }
}

export interface TownWorldEngineOptions {
  readonly pack: TownPack;
  readonly progress: ProgressStore;
  readonly clock: Clock;
  readonly rng: Rng;
  readonly homeBuildingId?: string;
  readonly initialAppearance?: CharacterAppearance;
  readonly initialMoney?: number;
  readonly normalDailyNeedTarget?: number;
  readonly initialLearnerLevel?: CefrLevel;
  readonly economyConfig?: TownEconomyOptions;
  readonly interactionConfig?: TownInteractionOptions;
  readonly quietMode?: boolean;
  readonly initialSave?: TownSave;
  readonly familyHouse?: FamilyHouseOptions;
  readonly utcOffsetMinutes?: number;
}

export interface ActiveChallenge {
  readonly targetWordId: string;
  readonly sceneItemIds: readonly string[];
  readonly acceptedPhrases: readonly string[];
  readonly speakingPromptText: string;
  readonly speakingClipId: string | null;
  readonly speakerId: string | null;
  readonly correctionClipId: string | null;
  readonly ruleId: string | null;
  readonly isIntroOnly: boolean;
  readonly isSessionRecheck: boolean;
  pendingWrongItemId: string | null;
  pendingWrongSpokenText: string | null;
}

const DEFAULT_APPEARANCE = makeCharacterAppearance({
  bodyId: 'default', skinToneId: 'default', hairId: 'default', hairColorId: 'default', accentColorId: 'default',
});

// town_engine_state.dart: mutable engine data and derived views.
export class WorldState {
  readonly changes = new Channel<TownSnapshot>();
  readonly events = new Channel<TownEvent>();
  readonly pack: TownPack;
  readonly progress: ProgressStore;
  readonly clock: Clock;
  readonly rng: Rng;
  readonly calendar: TownCalendar;
  readonly homeBuildingId: string;
  readonly economy: TownEconomyConfig;
  readonly interactions: TownInteractionConfig;
  readonly dialogue: DialogueSelector;
  readonly a1Stages: ReturnType<typeof extractA1Stages>;
  readonly initialLearnerLevel: CefrLevel;
  readonly explicitHome: boolean;

  normalDailyNeedTarget: number;
  townDay = 1;
  timeBlock: TownTimeBlock = 'morning';
  currentBuildingId: string;
  currentRoomId: string | null = null;
  money: number;
  appearance: CharacterAppearance;
  slumpLevel = 0;
  lastRealDayUtc: string;
  stopsCompletedInTownDay = 0;
  needsClearedToday = 0;
  newWordsMetToday = 0;
  newWordsMetYesterday = 0;
  savedWordCompletedToday = false;
  bingeSurplus = 0;
  streakRecordedDayUtc: string | null = null;
  quietMode: boolean;
  lifeStage: TownLifeStage | null = null;
  movedOutFlag: boolean | null = null;
  growUpHandledInSession = false;
  storedA1Stage: string | null = null;
  companionPokeCycle = 0;
  a1ExtraIntroQueue: string[] = [];
  armedBedTouchAreaId: string | null = null;

  ownedHomeItems: string[] = [];
  homeItemStates: Record<string, boolean> = {};
  placedHomeItemSpots: Record<string, string> = {};
  purchasedConsumables: Record<string, number> = {};
  paidExpenses: string[] = [];
  activePlans: TownPlan[] = [];
  recurringPlanIds = new Set<string>();
  gradedPlanWordsToday = new Set<string>();
  externalLearningOutcomeIdsToday = new Set<string>();
  lastResolvedPlans: PlanResolved[] = [];
  nextPlanSeq = 0;
  externalWorldFlags: Readonly<Record<string, unknown>> = {};

  activePrompt: TownActivePrompt | null = null;
  activeChallenge: ActiveChallenge | null = null;
  armedQuietBubbleOptionId: string | null = null;
  dailyState: TownDailyState = { weather: '', shopStock: {}, npcPresence: {} };
  lastSnapshotAtMs = -1;
  snapshot: TownSnapshot;

  constructor(options: TownWorldEngineOptions, checkpoint?: TownWorldCheckpoint['world']) {
    this.pack = options.pack;
    this.progress = options.progress;
    this.clock = options.clock;
    this.rng = options.rng;
    this.calendar = new TownCalendar(options.utcOffsetMinutes);
    this.lastRealDayUtc = checkpoint?.lastRealDayUtc ?? this.calendar.dayKey(this.clock.nowMs());
    this.explicitHome = options.homeBuildingId !== undefined;
    this.homeBuildingId = options.homeBuildingId ?? (
      buildingById(this.pack.layout, 'home')?.id ?? this.pack.layout.buildings[0]?.id ?? 'home'
    );
    this.money = checkpoint?.money ?? options.initialMoney ?? 0;
    this.appearance = copyAppearance(checkpoint?.appearance ?? options.initialAppearance ?? DEFAULT_APPEARANCE);
    this.normalDailyNeedTarget = checkpoint?.normalDailyNeedTarget ??
      Math.max(1, options.normalDailyNeedTarget ?? DEFAULT_NORMAL_DAILY_NEED_TARGET);
    this.initialLearnerLevel = options.initialLearnerLevel ?? 'a1';
    this.quietMode = checkpoint?.quietMode ?? options.quietMode ?? false;
    this.economy = new TownEconomyConfig(options.economyConfig);
    this.interactions = new TownInteractionConfig(options.interactionConfig);
    this.dialogue = new DialogueSelector(this.pack, { progress: this.progress });
    this.a1Stages = extractA1Stages(this.pack);
    if (checkpoint !== undefined) {
      this.currentBuildingId = checkpoint.currentBuildingId;
      this.snapshot = restoreWorldState(this, checkpoint);
      return;
    }
    if (this.learnerLevel !== 'a1') {
      this.lifeStage = 'a2_adult';
      this.movedOutFlag = true;
    } else if (packSupportsA1KidMode(this.pack)) {
      this.lifeStage = 'a1_kid';
      this.movedOutFlag = false;
    }
    this.currentBuildingId = this.activeHomeBuildingId;
    this.currentRoomId = this.entryRoom(this.currentBuildingId);
    if (options.initialSave === undefined) this.refreshDailyWorld();
    this.snapshot = this.buildSnapshot();
  }

  entryRoom(buildingId: string): string | null {
    return buildingById(this.pack.layout, buildingId)?.entryRoomId ?? null;
  }

  get room(): TownRoomLayout | undefined {
    return this.currentRoomId === null ? undefined : ownValue(this.pack.rooms, this.currentRoomId);
  }

  get learnerLevel(): CefrLevel {
    return resolveLearnerLevel(this.progress, this.initialLearnerLevel);
  }

  get isA1KidMode(): boolean { return this.lifeStage === 'a1_kid'; }
  get movedOut(): boolean { return this.movedOutFlag ?? this.lifeStage === 'a2_adult'; }
  get companionNpc() { return findCompanionNpc(this.pack, this.room); }
  get activeHomeBuildingId(): string {
    return this.isA1KidMode && !this.explicitHome && buildingById(this.pack.layout, 'family_house') !== null
      ? 'family_house' : this.homeBuildingId;
  }

  get unlockedA1Stages(): ReadonlySet<string> {
    return this.learnerLevel === 'a1'
      ? computeUnlockedA1Stages(this.pack, this.progress, this.economy.values.a1StageUnlockThreshold)
      : new Set(this.a1Stages.map((stage) => stage.id));
  }

  get a1Stage(): string | null {
    if (this.a1Stages.length > 0 &&
        (this.isA1KidMode || this.learnerLevel === 'a1' || this.storedA1Stage !== null)) {
      return [...this.unlockedA1Stages].at(-1) ?? this.a1Stages[0]?.id ?? null;
    }
    return this.storedA1Stage;
  }

  syncA1StageProgress(): void {
    if (this.lifeStage === null && this.learnerLevel !== 'a1') {
      this.lifeStage = 'a2_adult';
      this.movedOutFlag = true;
    }
    this.storedA1Stage = this.a1Stage;
  }

  effectiveWorldFlags(includeWeather = true): Readonly<Record<string, unknown>> {
    const stage = this.a1Stage;
    return {
      ...this.externalWorldFlags,
      ...(includeWeather && this.dailyState.weather ? { weather: this.dailyState.weather } : {}),
      ...(this.lifeStage === null ? {} : { lifeStage: this.lifeStage }),
      ...(this.movedOutFlag === null ? {} : { movedOut: this.movedOutFlag }),
      ...(stage === null ? {} : { a1Stage: stage }),
    };
  }

  get currentRoomCast() {
    return roomCast(this.pack, {
      currentBuildingId: this.currentBuildingId, currentRoomId: this.currentRoomId,
      timeBlock: this.timeBlock, townDay: this.townDay, learnerLevel: this.learnerLevel,
    }, this.lifeStage, this.effectiveWorldFlags(), this.dailyState.npcPresence[this.currentBuildingId]);
  }

  get unlockedSituations(): ReadonlySet<string> {
    return computeUnlockedSituations(
      this.pack, this.progress, this.learnerLevel, this.economy.values.situationUnlockThreshold,
    );
  }

  get unlockedBuildingIds(): ReadonlySet<string> {
    const level = this.learnerLevel;
    const situations = this.unlockedSituations;
    const stages = this.unlockedA1Stages;
    const home = this.activeHomeBuildingId;
    const unlocked = new Set([home]);
    for (const building of this.pack.layout.buildings) {
      if (buildingUnlocked(building, home, this.pack, this.progress, level, situations, stages,
        this.isA1KidMode, this.economy.values.buildingSituationRequirements[building.id])) {
        unlocked.add(building.id);
      }
    }
    return unlocked;
  }

  isItemUnlocked(id: string): boolean {
    const item = ownValue(this.pack.items, id);
    return item !== undefined && itemUnlocked(item, this.learnerLevel, this.unlockedSituations, this.unlockedA1Stages);
  }

  isItemEligibleForSpeaking(id: string): boolean {
    const item = ownValue(this.pack.items, id);
    if (item !== undefined) {
      return isItemEligibleForSpeaking(this.progress, item, this.economy.values.receptiveFirstMinPasses);
    }
    const saved = findAddedWord(this.progress, id);
    return saved !== null && this.progress.openForSpeaking(addedWordKey(saved.word));
  }

  eligibleSkillsFor(id: string): ReadonlySet<Skill> {
    return new Set<Skill>(this.isItemEligibleForSpeaking(id) ? ['ear', 'read', 'mouth'] : ['ear', 'read']);
  }

  get activeHomeCapabilities(): ReadonlySet<string> {
    const caps = new Set<string>();
    for (const [id, placed] of Object.entries(this.homeItemStates)) {
      if (!placed) continue;
      const item = ownValue(this.pack.items, id);
      for (const cap of item === undefined
        ? this.economy.values.homeItemCapabilities[id] ?? []
        : this.economy.capabilitiesForItem(item)) caps.add(cap);
    }
    return caps;
  }

  inspectNeeds(atMs = this.clock.nowMs(), unlocked = this.unlockedBuildingIds): TownNeedReport {
    return evaluateNeeds(this.pack, this.progress, atMs, unlocked,
      this.economy.values.receptiveFirstMinPasses, new Set<NeedArea>(this.isA1KidMode ? ['bills'] : []));
  }

  get dailyNeedsMet(): boolean {
    return (this.needsClearedToday > 0 || this.newWordsMetToday > 0 || this.savedWordCompletedToday) &&
      !this.inspectNeeds().hasAnyNeed;
  }

  get bingeImmunityActive(): boolean {
    return this.newWordsMetYesterday >= bingeNewWordThreshold(this.normalDailyNeedTarget) || this.bingeSurplus > 0;
  }

  recordStreakDayIfMet(): void {
    if (this.streakRecordedDayUtc === this.lastRealDayUtc || !this.dailyNeedsMet) return;
    this.streakRecordedDayUtc = this.lastRealDayUtc;
    recordStreakDay(this.progress);
  }

  creditNeedClearedIfActive(area: NeedArea | null): void {
    const needs = this.inspectNeeds();
    if (area === null ? needs.hasAnyNeed : needs.dueCoreCounts[area] > 0) {
      this.needsClearedToday += 1;
      this.slumpLevel = Math.max(0, this.slumpLevel - 1);
    }
  }

  itemByWordOrLemma(id: string): TownItem | undefined {
    return ownValue(this.pack.items, id) ?? Object.values(this.pack.items).find((item) => item.lemma === id);
  }

  ensureWordMet(key: string): void {
    if (isMet(this.progress, key)) return;
    markMet(this.progress, key);
    this.newWordsMetToday += 1;
  }

  refreshDailyWorld(): void {
    this.dailyState = refreshDailyState(this.pack, this.rng, this.economy, this.unlockedBuildingIds);
  }

  clearPrompt(): void {
    this.activePrompt = null;
    this.activeChallenge = null;
    this.armedQuietBubbleOptionId = null;
  }

  buildSnapshot(): TownSnapshot {
    this.lastSnapshotAtMs = this.clock.nowMs();
    this.syncA1StageProgress();
    const unlockedBuildingIds = this.unlockedBuildingIds;
    const { areaNeeds, buildingNeeds } = this.inspectNeeds(this.lastSnapshotAtMs, unlockedBuildingIds);
    return Object.freeze({
      currentBuildingId: this.currentBuildingId, currentRoomId: this.currentRoomId,
      timeBlock: this.timeBlock, townDay: this.townDay, learnerLevel: this.learnerLevel,
      areaNeeds, buildingNeeds, slumpTier: slumpTierForLevel(this.slumpLevel),
      activePrompt: this.activePrompt, homeItemStates: Object.freeze({ ...this.homeItemStates }),
      ownedHomeItems: Object.freeze([...this.ownedHomeItems]), activePlans: Object.freeze([...this.activePlans]),
      money: this.money, appearance: this.appearance, unlockedBuildingIds, quietMode: this.quietMode,
    });
  }

  refresh(emit = true, forceEmit = true): void {
    const next = this.buildSnapshot();
    const changed = forceEmit || !equalValues(this.snapshot, next);
    this.snapshot = next;
    if (emit && changed) this.changes.emit(next);
  }
}

export function copyAppearance(appearance: CharacterAppearance): CharacterAppearance {
  return Object.freeze({ ...appearance, gearIds: Object.freeze([...appearance.gearIds]) });
}

export function canonicalProgressKey(progress: ProgressStore, pack: TownPack, id: string): string {
  const item = ownValue(pack.items, id);
  if (item !== undefined) return townItemProgressKey(item);
  const saved = findAddedWord(progress, id);
  return saved === null ? id : addedWordKey(saved.word);
}

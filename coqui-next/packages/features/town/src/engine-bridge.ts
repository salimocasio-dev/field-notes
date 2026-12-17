import {
  buildingById,
  CEFR_LEVELS,
  recordedClipIds,
  supportsHouseTurns,
  supportsTownProgress,
  type CefrLevel,
  type CharacterAppearance,
  type Clock,
  type KeyValueStore,
  type ProgressStore,
  type Rng,
  type TownActivePrompt,
  type TownEngine,
  type TownEvent,
  type TownNpc,
  type TownPack,
  type TownSave,
  type TownSnapshot,
} from '@coqui/contracts';
import {
  FAMILY_HOUSE_GRAPH,
  FAMILY_HOUSE_ROOMS,
  FAMILY_HOUSE_STEPS,
  familyHouseBeat,
  findCompanionNpc,
  finishFamilyHouseSleep,
  HOUSE_DRAWS,
  houseQuestNumber,
  initialFamilyHouseState,
  isA1GraduationReady,
  isItemEligibleForSpeaking,
  reduceFamilyHouse,
  refreshDailyState,
  shouldTriggerGrowUp,
  TownEconomyConfig,
  WRONG_ITEM_CONFIRM_OPTION_ID,
  WRONG_ITEM_RETRY_OPTION_ID,
  type A1StageExamHandoff,
  type FamilyHouseContext,
  type FamilyHouseInput,
  type FamilyHouseRoom,
  type FamilyHouseState,
  type FamilyHouseStep,
  type FamilyHouseView,
  type TownDailyState,
  type TownMoveOut,
} from '@coqui/world';
import {
  hasMovedOut,
  LIFE_STAGE_ADULT,
  LIFE_STAGE_KID,
  lifeStageOf,
  persistWorldFlags,
} from './save-store.ts';

const FAMILY_HOUSE_FLAG = 'quest.family_house';

const FAMILY_HOUSE_ROOM_VALUES: readonly FamilyHouseRoom[] = Object.values(FAMILY_HOUSE_ROOMS);

const DEFAULT_SCRIPTED_PROP_IDS: Readonly<Partial<Record<FamilyHouseRoom, ReadonlySet<string>>>> = {
  [FAMILY_HOUSE_ROOMS.front]: new Set([
    'porch_shutters',
    'porch_table_water',
    'porch_table_juice',
    'porch_side_table',
    'plant_big_planter',
    'plant_small_pot_1',
    'plant_small_pot_2',
    'plant_window_box',
    'porch_chair_empty_glass',
    'porch_chair_kid',
    'porch_chair_mama',
    'porch_chair_1',
    'porch_chair_2',
    'porch_umbrella',
  ]),
  [FAMILY_HOUSE_ROOMS.living]: new Set([
    'living_empty_glass',
    'living_table',
    'living_chair',
    'living_sofa',
  ]),
  [FAMILY_HOUSE_ROOMS.kitchen]: new Set(['kitchen_guineo']),
  [FAMILY_HOUSE_ROOMS.patio]: new Set(['patio_flowers', 'patio_ball_big', 'patio_ball_small']),
  [FAMILY_HOUSE_ROOMS.bathroom]: new Set(['bathroom_sink']),
  [FAMILY_HOUSE_ROOMS.bedroom]: new Set(['bedroom_bed']),
};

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

export function isFamilyHouseRoomId(value: string | null | undefined): value is FamilyHouseRoom {
  return value != null && FAMILY_HOUSE_ROOM_VALUES.some((room) => room === value);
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

export function resolveShopCatalogIds(
  engine: TownEngine,
  pack: TownPack,
  snapshot: TownSnapshot,
  rng: Rng,
): readonly string[] {
  const caps = worldCapabilitiesOf(engine);
  if (caps.dailyState !== undefined) {
    return caps.dailyState.shopStock[snapshot.currentBuildingId] ?? [];
  }
  const daily = refreshDailyState(pack, rng, DEFAULT_ECONOMY, snapshot.unlockedBuildingIds);
  return daily.shopStock[snapshot.currentBuildingId] ?? [];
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

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function stringArray(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : [];
}

function restoreLocalHouseState(
  rawFlag: unknown,
  room: FamilyHouseRoom,
): FamilyHouseState {
  const initial = initialFamilyHouseState(room);
  if (!isRecord(rawFlag)) return initial;
  const script = isRecord(rawFlag['scriptState']) ? rawFlag['scriptState'] : {};
  const stepCandidate = script['step'];
  const step: FamilyHouseStep =
    FAMILY_HOUSE_STEPS.find((candidate) => candidate === stepCandidate) ?? initial.step;
  const phaseRaw = script['headlessPhase'];
  const phase: FamilyHouseState['phase'] =
    phaseRaw === 'task' ||
    phaseRaw === 'intro' ||
    phaseRaw === 'turn' ||
    phaseRaw === 'resolve' ||
    phaseRaw === 'settle' ||
    phaseRaw === 'sleep'
      ? phaseRaw
      : FAMILY_HOUSE_GRAPH[step].startIn ?? 'task';
  const beats = Array.isArray(script['headlessBeats']) ? stringArray(script['headlessBeats']) : [];
  const heldItemId =
    typeof script['heldItemId'] === 'string' && script['heldItemId'] !== ''
      ? script['heldItemId']
      : null;
  const heldLiquidId =
    heldItemId === 'item_water' ? 'water' : heldItemId === 'item_juice' ? 'juice' : null;
  const heldPropId =
    typeof script['heldPropId'] === 'string' && script['heldPropId'] !== ''
      ? script['heldPropId']
      : heldLiquidId !== null
        ? `porch_${heldLiquidId}_glass_full`
        : heldItemId;
  const heldCanDrink = script['heldCanDrink'] === true && heldItemId !== null;
  return {
    ...initial,
    step,
    room,
    phase,
    beats,
    heldItemId,
    heldPropId,
    heldLiquidId,
    heldCanDrink,
    completedQuests: stringArray(script['completedQuests']),
    provenNeeds: stringArray(rawFlag['provenNeeds']),
    fields: { ...initial.fields, ...script },
  };
}

function encodeLocalHouseFlag(
  previousFlag: unknown,
  state: FamilyHouseState,
): Readonly<Record<string, unknown>> {
  const prev = isRecord(previousFlag) ? previousFlag : {};
  const quest = houseQuestNumber(state.step);
  return {
    ...prev,
    v: 1,
    questNumber: quest,
    heldItemId: state.heldItemId,
    heldPropId: state.heldPropId,
    heldLiquidId: state.heldLiquidId,
    heldCanDrink: state.heldCanDrink,
    provenNeeds: [...state.provenNeeds].sort(),
    scriptState: {
      ...state.fields,
      scriptVersion: 4,
      step: state.step,
      quest,
      heldItemId: state.heldItemId,
      heldPropId: state.heldPropId,
      heldLiquidId: state.heldLiquidId,
      heldCanDrink: state.heldCanDrink,
      completedQuests: [...state.completedQuests].sort(),
      headlessPhase: state.phase,
      headlessBeats: [...state.beats],
      turnActive: state.phase === 'turn',
      turnModelPlaying: state.phase === 'turn' && state.beats.length > 0,
    },
  };
}

function nextDoorToRoom(
  pack: TownPack,
  from: FamilyHouseRoom,
  to: FamilyHouseRoom,
): string | null {
  if (from === to) return null;
  const visited = new Set<FamilyHouseRoom>([from]);
  const doorsOf = (room: FamilyHouseRoom) =>
    (pack.rooms[room]?.doorways ?? []).filter(
      (door) =>
        door.targetKind === 'room' &&
        isFamilyHouseRoomId(door.targetRoomId) &&
        pack.rooms[door.targetRoomId]?.buildingId === 'family_house',
    );
  const queue = doorsOf(from).map((door) => ({ room: door.targetRoomId, firstId: door.id }));
  for (const node of queue) {
    if (!isFamilyHouseRoomId(node.room) || visited.has(node.room)) continue;
    if (node.room === to) return node.firstId;
    visited.add(node.room);
    for (const door of doorsOf(node.room)) {
      queue.push({ room: door.targetRoomId, firstId: node.firstId });
    }
  }
  return null;
}

export interface LocalFamilyHouseDeps {
  readonly engine: TownEngine;
  readonly pack: TownPack;
  readonly progress: ProgressStore;
  readonly store: KeyValueStore;
  readonly clock: Clock;
  readonly rng: Rng;
}

/**
 * Fallback headless Family House runner used when `TownEngine` is a wrapper such as `AppTownEngine`
 * that does not yet forward `TownWorldEngine.familyHouse` methods.
 */
export class LocalFamilyHouseRunner {
  #state: FamilyHouseState | null = null;
  #cue: object = Object.freeze({});
  #speechAvailable = true;
  readonly #listeners = new Set<() => void>();

  subscribe(listener: () => void): () => void {
    this.#listeners.add(listener);
    return () => {
      this.#listeners.delete(listener);
    };
  }

  private notify(): void {
    for (const listener of [...this.#listeners]) listener();
  }

  private buildContext(deps: LocalFamilyHouseDeps): FamilyHouseContext | null {
    const { engine, pack, progress } = deps;
    if (!supportsHouseTurns(pack) || pack.houseTurns === null) return null;
    const recordings = recordedClipIds(pack) ?? new Set<string>();
    return {
      pack,
      houseTurns: pack.houseTurns,
      availableRecordings: recordings,
      scriptedPropIds: DEFAULT_SCRIPTED_PROP_IDS,
      gender: engine.state.appearance.sex === 'female' ? 'girl' : 'boy',
      speechEnabled: this.#speechAvailable && !engine.state.quietMode,
      canSpeak: (itemId: string) => {
        const item = pack.items[itemId];
        return item !== undefined && isItemEligibleForSpeaking(progress, item);
      },
      mouthAttempts: (itemId: string) => {
        const item = pack.items[itemId];
        if (item === undefined) return 0;
        const record = progress.word(item.lemma);
        return (record?.mouth.bien ?? 0) + (record?.mouth.fallos ?? 0);
      },
    };
  }

  private ensureState(deps: LocalFamilyHouseDeps): FamilyHouseState | null {
    const { engine } = deps;
    const saved = engine.exportSave();
    const isKid = resolveIsA1KidMode(engine, saved, engine.state);
    const room = engine.state.currentRoomId;
    if (!isKid || engine.state.currentBuildingId !== 'family_house' || !isFamilyHouseRoomId(room)) {
      return null;
    }
    if (this.#state !== null && this.#state.room !== room) {
      this.#state = null;
      this.#cue = Object.freeze({});
    }
    if (this.#state === null) {
      this.#state = restoreLocalHouseState(saved.worldFlags[FAMILY_HOUSE_FLAG], room);
    }
    return this.#state;
  }

  view(deps: LocalFamilyHouseDeps): FamilyHouseView | null {
    const context = this.buildContext(deps);
    if (context === null) return null;
    const state = this.ensureState(deps);
    if (state === null) return null;
    const beat = state.beats[0];
    const playback = beat === undefined ? null : familyHouseBeat(context, beat);
    const node = FAMILY_HOUSE_GRAPH[state.step];
    const isChoice =
      state.phase === 'turn' &&
      beat === undefined &&
      (node.turn?.kind === 'choice' || node.turn?.kind === 'elige');
    const canSpeak =
      state.phase === 'turn' &&
      beat === undefined &&
      context.speechEnabled &&
      state.fields['houseSpeechClosed'] !== true &&
      state.step === 'q0SayMami';
    return {
      cue: this.#cue,
      step: state.step,
      quest: houseQuestNumber(state.step),
      room: state.room,
      playback,
      missingBeat: beat !== undefined && playback === null ? beat : null,
      choices: isChoice ? ['yes', 'no'] : [],
      canSpeak,
      heldItemId: state.heldItemId,
      heldPropId: state.heldPropId,
      heldLiquidId: state.heldLiquidId,
      heldCanDrink: state.heldCanDrink,
      provenNeeds: [...state.provenNeeds],
      completedQuests: [...state.completedQuests],
      doorTarget: nextDoorToRoom(deps.pack, state.room, node.room),
      waitsForTimeout:
        beat === undefined &&
        (state.phase === 'settle' ||
          node.help !== undefined ||
          (state.phase === 'turn' &&
            (node.turn?.kind === 'plain' || node.turn?.kind === 'tutorial' || canSpeak))),
      needsSleep: state.phase === 'sleep' && beat === undefined,
    };
  }

  setSpeechAvailable(deps: LocalFamilyHouseDeps, available: boolean): void {
    if (available === this.#speechAvailable) return;
    if (!available) {
      this.apply(deps, this.#cue, { kind: 'speechUnavailable' });
    }
    this.#speechAvailable = available;
    this.#cue = Object.freeze({});
    this.notify();
  }

  apply(deps: LocalFamilyHouseDeps, cue: object, input: FamilyHouseInput): boolean {
    if (cue !== this.#cue) return false;
    const context = this.buildContext(deps);
    const state = this.ensureState(deps);
    if (context === null || state === null) return false;
    const drawIndex = Math.floor(
      Math.max(0, Math.min(0.999999, deps.rng.next())) * HOUSE_DRAWS.length,
    );
    const result = reduceFamilyHouse(context, state, input, {
      draw: HOUSE_DRAWS[drawIndex] ?? 'GP',
      ballsSwapped: deps.rng.next() < 0.5,
    });
    if (result === null) return false;
    this.commit(deps, result.state, result.met);
    return true;
  }

  sleep(deps: LocalFamilyHouseDeps, cue: object): TownEvent | null {
    const current = this.view(deps);
    if (cue !== this.#cue || current?.needsSleep !== true || this.#state === null) return null;
    const context = this.buildContext(deps);
    if (context === null) return null;
    const fromDay =
      typeof this.#state.fields['pendingSleepFromDay'] === 'number'
        ? this.#state.fields['pendingSleepFromDay']
        : deps.engine.state.townDay;
    const event =
      deps.engine.state.townDay <= fromDay
        ? deps.engine.dispatch({ type: 'sleepAtHome' })
        : null;
    const finished = finishFamilyHouseSleep(
      context,
      this.#state,
      fromDay,
      deps.engine.state.townDay,
    );
    if (finished !== null) {
      this.commit(deps, finished.state, finished.met);
    }
    return event;
  }

  private commit(
    deps: LocalFamilyHouseDeps,
    nextState: FamilyHouseState,
    metItems: readonly string[],
  ): void {
    const { engine, pack, progress, store, clock } = deps;
    if (supportsTownProgress(progress)) {
      for (const itemId of metItems) {
        const item = pack.items[itemId];
        if (item !== undefined) progress.markMet(item.lemma);
      }
    }
    this.#state = nextState;
    this.#cue = Object.freeze({});
    const currentSave = engine.exportSave();
    const encodedFlag = encodeLocalHouseFlag(currentSave.worldFlags[FAMILY_HOUSE_FLAG], nextState);
    void persistWorldFlags({
      store,
      engine,
      clock,
      worldFlags: { [FAMILY_HOUSE_FLAG]: encodedFlag },
    }).catch(() => {});
    if (engine.state.currentRoomId !== nextState.room) {
      engine.dispatch({
        type: 'travelTo',
        buildingId: 'family_house',
        roomId: nextState.room,
      });
    }
    this.notify();
  }
}

export { LIFE_STAGE_ADULT };

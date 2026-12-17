import {
  isMet,
  markMet,
  needsSessionRecheck,
  recordedClipIds,
  slotForStep,
  supportsHouseTurns,
  supportsTownProgress,
  townItemProgressKey,
  type Clock,
  type KeyValueStore,
  type ProgressStore,
  type Rng,
  type TownEngine,
  type TownEvent,
  type TownPack,
} from '@coqui/contracts';
import {
  FAMILY_HOUSE_GRAPH,
  FAMILY_HOUSE_ROOMS,
  FAMILY_HOUSE_STEPS,
  familyHouseBeat,
  finishFamilyHouseSleep,
  HOUSE_DRAWS,
  houseQuestNumber,
  initialFamilyHouseState,
  reduceFamilyHouse,
  type FamilyHouseContext,
  type FamilyHouseInput,
  type FamilyHouseRoom,
  type FamilyHouseState,
  type FamilyHouseStep,
  type FamilyHouseTransition,
  type FamilyHouseView,
} from '@coqui/world';
import {
  LIFE_STAGE_KID,
  hasMovedOut,
  lifeStageOf,
  persistWorldFlags,
} from './save-store.ts';

const FAMILY_HOUSE_FLAG = 'quest.family_house';
const FAMILY_HOUSE_ROOM_VALUES: readonly FamilyHouseRoom[] = Object.values(FAMILY_HOUSE_ROOMS);
const HOUSE_PHASES: readonly FamilyHouseState['phase'][] = [
  'task',
  'intro',
  'turn',
  'resolve',
  'settle',
  'sleep',
];

const QUEST_STARTS: readonly FamilyHouseStep[] = [
  'q0SayMami',
  'q1TapDoor',
  'q2HowAreYou',
  'q3PickWater1',
  'q4PickJuice',
  'q5PickWater1',
  'q6NeedThirst',
  'q7PickGlass',
  'q8EnterLiving',
  'q9EnterKitchen',
  'q10PickGuineo',
  'q11NeedMessy',
  'q12GoFrontWater',
  'q13GoBath',
  'q14GoFront',
  'q15NeedMessySelf',
];

const CAN_DRINK_DEFAULT_STEPS: ReadonlySet<FamilyHouseStep> = new Set([
  'q6DrinkWater',
  'q6DrinkJuice',
  'q9EatGuineo',
  'q9EatSecondGuineo',
  'q13TakeEat',
  'q14CheckToma',
]);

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

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function stringArray(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : [];
}

function stringOrNull(value: unknown): string | null {
  return typeof value === 'string' && value !== '' ? value : null;
}

function houseQuestId(quest: number): string {
  return `quest_house_${String(quest).padStart(2, '0')}`;
}

export function isFamilyHouseRoomId(value: string | null | undefined): value is FamilyHouseRoom {
  return value != null && FAMILY_HOUSE_ROOM_VALUES.some((room) => room === value);
}

function resumePhase(
  step: FamilyHouseStep,
  fields: FamilyHouseState['fields'],
): FamilyHouseState['phase'] {
  switch (step) {
    case 'q5WaterSmall':
      if (fields['plantSmall1'] === 'watered' || fields['plantSmall2'] === 'watered') return 'intro';
      break;
    case 'q6JuiceOffer':
      if (fields['q06ChoseYes'] === false) return 'settle';
      break;
    case 'q10GivePapaGuineo':
      if (fields['kitchenGuineo'] === 'given') return 'intro';
      break;
    case 'q13TakeEat':
      if (fields['kitchenGuineo'] === 'eaten') return 'intro';
      break;
    case 'q14CheckVaso':
      if (fields['porchChairEmptyGlass'] === 'on_table') return 'resolve';
      break;
    case 'q14AbuelaRests':
      if (fields['q14DuskPausePending'] === true) return 'settle';
      break;
    case 'q15CheckAbre':
      if (fields['porchDoor'] === 'open') return 'resolve';
      break;
    case 'q15SleepBed':
      if (
        typeof fields['pendingSleepFromDay'] === 'number' ||
        fields['bedroomBed'] === 'tucked_in'
      ) {
        return 'sleep';
      }
      break;
    default:
      break;
  }
  return FAMILY_HOUSE_GRAPH[step].startIn ?? 'task';
}

function promptBeatsForStep(
  step: FamilyHouseStep,
  fields: FamilyHouseState['fields'],
): readonly string[] {
  const draw = fields['q12Draw'];
  if (step === 'q12Ball1') return [`q12_6_u${draw === 'GG' || draw === 'GP' ? '1' : '2'}`];
  if (step === 'q12Ball2') return [`q12_7_u${draw === 'GG' || draw === 'PG' ? '1' : '2'}`];
  if (step === 'q12Ball3') return [`q12_8_u${draw === 'PP' ? '1' : '2'}`];
  return FAMILY_HOUSE_GRAPH[step].prompt ?? [];
}

function resumeBeats(
  step: FamilyHouseStep,
  phase: FamilyHouseState['phase'],
  fields: FamilyHouseState['fields'],
): readonly string[] {
  if (phase === 'resolve' && step === 'q14CheckVaso') return ['q14_8_u2'];
  if (phase === 'resolve' && step === 'q15CheckAbre') return ['q15_1_u2'];
  if (phase === 'sleep' && typeof fields['pendingSleepFromDay'] !== 'number') return ['q15_5_u2'];
  if (phase === 'settle' && (step === 'q6JuiceOffer' || step === 'q14AbuelaRests')) return [];
  if (phase === 'intro') {
    if (step === 'q5WaterSmall') return ['q05_5_u2'];
    if (step === 'q10GivePapaGuineo') return ['q10_2_u2'];
    if (step === 'q13TakeEat') return ['q13_4_u1'];
  }
  return phase === 'sleep' ? [] : promptBeatsForStep(step, fields);
}

function restoreLocalHouseState(rawFlag: unknown, room: FamilyHouseRoom): FamilyHouseState {
  const initial = initialFamilyHouseState(room);
  if (!isRecord(rawFlag) || Object.keys(rawFlag).length === 0) return initial;
  const script = isRecord(rawFlag['scriptState']) ? rawFlag['scriptState'] : {};
  const legacyQuest = rawFlag['questNumber'];
  const step: FamilyHouseStep =
    FAMILY_HOUSE_STEPS.find((candidate) => candidate === script['step']) ??
    (typeof legacyQuest === 'number' && Number.isFinite(legacyQuest)
      ? legacyQuest >= 16
        ? 'q15Done'
        : QUEST_STARTS[Math.max(0, Math.trunc(legacyQuest))] ?? initial.step
      : initial.step);
  const fields: Readonly<Record<string, unknown>> = { ...initial.fields, ...script };
  const phase: FamilyHouseState['phase'] =
    HOUSE_PHASES.find((candidate) => candidate === script['headlessPhase']) ??
    resumePhase(step, fields);
  const beats = Array.isArray(script['headlessBeats'])
    ? stringArray(script['headlessBeats'])
    : resumeBeats(step, phase, fields);
  const savedHeld = stringOrNull(
    Object.hasOwn(script, 'heldItemId') ? script['heldItemId'] : rawFlag['heldItemId'],
  );
  const heldItemId = savedHeld ?? (step === 'q14CheckToma' ? 'item_water' : null);
  const heldLiquidId =
    heldItemId === 'item_water' ? 'water' : heldItemId === 'item_juice' ? 'juice' : null;
  const defaultHeldProp =
    heldItemId === null
      ? null
      : heldLiquidId !== null
        ? `porch_${heldLiquidId}_glass_full`
        : heldItemId;
  const heldPropId =
    heldItemId === null
      ? null
      : stringOrNull(script['heldPropId'] ?? rawFlag['heldPropId']) ?? defaultHeldProp;
  const rawCanDrink = script['heldCanDrink'] ?? rawFlag['heldCanDrink'];
  const heldCanDrink =
    heldItemId !== null &&
    (typeof rawCanDrink === 'boolean' && savedHeld !== null
      ? rawCanDrink
      : CAN_DRINK_DEFAULT_STEPS.has(step));
  const completedQuests = Object.hasOwn(script, 'completedQuests')
    ? stringArray(script['completedQuests'])
    : Array.from(
        { length: step === 'q15Done' ? 16 : houseQuestNumber(step) },
        (_, index) => houseQuestId(index),
      );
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
    completedQuests,
    provenNeeds: stringArray(rawFlag['provenNeeds']),
    fields,
  };
}

function encodeLocalHouseFlag(
  previousFlag: unknown,
  state: FamilyHouseState,
  taughtLedger: Readonly<Record<string, unknown>>,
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
    taughtLedger,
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
): { readonly id: string; readonly targetRoomId: string | null } | null {
  if (from === to) return null;
  const visited = new Set<FamilyHouseRoom>([from]);
  const doorsOf = (room: FamilyHouseRoom) =>
    (pack.rooms[room]?.doorways ?? []).filter(
      (door) =>
        door.targetKind === 'room' &&
        isFamilyHouseRoomId(door.targetRoomId) &&
        pack.rooms[door.targetRoomId]?.buildingId === 'family_house',
    );
  const queue = doorsOf(from).map((door) => ({ room: door.targetRoomId, first: door }));
  for (const node of queue) {
    if (!isFamilyHouseRoomId(node.room) || visited.has(node.room)) continue;
    if (node.room === to) return node.first;
    visited.add(node.room);
    for (const door of doorsOf(node.room)) {
      queue.push({ room: door.targetRoomId, first: node.first });
    }
  }
  return null;
}

function localHouseCanSpeak(context: FamilyHouseContext, state: FamilyHouseState): boolean {
  if (state.phase !== 'turn' || state.beats.length > 0) return false;
  if (!context.speechEnabled || state.fields['houseSpeechClosed'] === true) return false;
  if (state.step === 'q0SayMami') return true;
  const slot = slotForStep(context.houseTurns, state.step);
  return (
    slot !== null &&
    state.fields['firstHouseVisitDone'] === true &&
    stringArray(state.fields['lapPlan']).includes(slot.id) &&
    slot.options.every((option) => context.canSpeak(option.coreItemId))
  );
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
  #lastSpeechAccepted = false;
  readonly #listeners = new Set<() => void>();

  get lastSpeechAccepted(): boolean {
    return this.#lastSpeechAccepted;
  }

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
        return item !== undefined && progress.openForSpeaking(townItemProgressKey(item));
      },
      mouthAttempts: (itemId: string) => {
        const item = pack.items[itemId];
        return item === undefined ? 0 : progress.word(townItemProgressKey(item))?.mouth.n ?? 0;
      },
    };
  }

  private ensureState(deps: LocalFamilyHouseDeps): FamilyHouseState | null {
    const { engine } = deps;
    const saved = engine.exportSave();
    const isKid =
      lifeStageOf(saved, engine.state.learnerLevel) === LIFE_STAGE_KID && !hasMovedOut(saved);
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
    const canSpeak = localHouseCanSpeak(context, state);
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
      doorTarget: nextDoorToRoom(deps.pack, state.room, node.room)?.id ?? null,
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
    const patioDoor =
      state.step === 'q12GoPatio' && input.kind === 'door'
        ? nextDoorToRoom(deps.pack, state.room, FAMILY_HOUSE_GRAPH.q12GoPatio.room)
        : null;
    const shouldDraw =
      input.kind === 'door' &&
      patioDoor?.id === input.id &&
      patioDoor.targetRoomId === FAMILY_HOUSE_GRAPH.q12GoPatio.room &&
      !HOUSE_DRAWS.some((draw) => draw === state.fields['q12Draw']);
    const random =
      shouldDraw && state.beats.length === 0
        ? {
            draw:
              HOUSE_DRAWS[
                Math.floor(Math.max(0, Math.min(0.999999, deps.rng.next())) * HOUSE_DRAWS.length)
              ] ?? 'GP',
            ballsSwapped: deps.rng.next() < 0.5,
          }
        : undefined;
    const result = reduceFamilyHouse(context, state, input, random);
    if (input.kind === 'speech') {
      this.#lastSpeechAccepted = result !== null && result.spoken !== null;
    }
    if (result === null) return false;
    this.commit(deps, state, result);
    return true;
  }

  sleep(deps: LocalFamilyHouseDeps, cue: object): TownEvent | null {
    const current = this.view(deps);
    if (cue !== this.#cue || current?.needsSleep !== true || this.#state === null) return null;
    const context = this.buildContext(deps);
    if (context === null) return null;
    const previous = this.#state;
    const fromDay =
      typeof previous.fields['pendingSleepFromDay'] === 'number'
        ? previous.fields['pendingSleepFromDay']
        : deps.engine.state.townDay;
    const event =
      deps.engine.state.townDay <= fromDay
        ? deps.engine.dispatch({ type: 'sleepAtHome' })
        : null;
    const finished = finishFamilyHouseSleep(
      context,
      previous,
      fromDay,
      deps.engine.state.townDay,
    );
    if (finished !== null) {
      this.commit(deps, previous, finished);
    }
    return event;
  }

  private commit(
    deps: LocalFamilyHouseDeps,
    previous: FamilyHouseState,
    result: FamilyHouseTransition,
  ): void {
    const { engine, pack, progress, store, clock } = deps;
    const currentSave = engine.exportSave();
    const rawFlag = isRecord(currentSave.worldFlags[FAMILY_HOUSE_FLAG])
      ? currentSave.worldFlags[FAMILY_HOUSE_FLAG]
      : {};
    const ledger: Record<string, unknown> = isRecord(rawFlag['taughtLedger'])
      ? { ...rawFlag['taughtLedger'] }
      : {};
    const quest = houseQuestNumber(previous.step);
    const now = clock.nowMs();

    // Match FamilyHouseSession.commit + LearningOutcomes.recordFamilyHouseCheck
    if (result.check !== null) {
      const item = pack.items[result.check.itemId];
      if (item !== undefined) {
        const key = townItemProgressKey(item);
        const ear = progress.word(key)?.ear;
        const entry = ledger[key];
        const entryTime = isRecord(entry) ? entry['atMs'] ?? entry['at'] : undefined;
        const withinTeachingInterval =
          isRecord(entry) &&
          typeof entry['quest'] === 'number' &&
          quest - entry['quest'] < 2 &&
          typeof entryTime === 'number' &&
          now - entryTime < 10 * 60 * 1000;
        const notDueYet = (ear?.n ?? 0) > 0 && (ear?.due ?? 0) > now;
        if (
          !withinTeachingInterval &&
          !notDueYet &&
          (needsSessionRecheck(progress, key) || progress.due('ear', now).includes(key))
        ) {
          progress.answer(key, 'ear', { ok: result.check.passed });
          if (!result.check.passed) {
            ledger[key] = { quest, atMs: now };
          }
        }
      }
    }

    // Match LearningOutcomes.recordFamilyHouseMet
    for (const itemId of result.met) {
      const item = pack.items[itemId];
      if (item === undefined) continue;
      const key = townItemProgressKey(item);
      if (isMet(progress, key)) continue;
      if (!supportsTownProgress(progress)) {
        if ((progress.word(key)?.ear.n ?? 0) > 0) continue;
        progress.answer(key, 'ear', { ok: true, intro: true });
      } else {
        markMet(progress, key);
      }
      ledger[key] = { quest, atMs: now };
    }

    // Match LearningOutcomes.recordFamilyHouseSpeech
    if (result.spoken !== null && !engine.state.quietMode) {
      const item = pack.items[result.spoken];
      if (item !== undefined) {
        const key = townItemProgressKey(item);
        if (progress.openForSpeaking(key)) {
          if (supportsTownProgress(progress) && !isMet(progress, key)) {
            markMet(progress, key);
          }
          progress.answer(key, 'mouth', { ok: true });
        }
      }
    }

    const nextState = result.state;
    const fields: Record<string, unknown> = {
      ...nextState.fields,
      lastEnteredRoomId: nextState.room,
    };
    if (nextState.phase === 'sleep' && fields['pendingSleepFromDay'] == null) {
      fields['pendingSleepFromDay'] = engine.state.townDay;
    }
    if (nextState.step === 'q15Done') {
      fields['pendingSleepFromDay'] = null;
    }
    const houseTurns = supportsHouseTurns(pack) ? pack.houseTurns : null;
    const usedTurn =
      result.turnUsed ??
      (nextState.phase === 'turn' && previous.phase !== 'turn' && houseTurns !== null
        ? slotForStep(houseTurns, nextState.step)?.id ?? null
        : null);
    if (usedTurn !== null && stringArray(fields['lapPlan']).includes(usedTurn)) {
      for (const listKey of ['lapServed', 'roundServed']) {
        fields[listKey] = [...new Set([...stringArray(fields[listKey]), usedTurn])];
      }
    }
    fields['lapCompletedQuests'] = [
      ...new Set([
        ...stringArray(fields['lapCompletedQuests']),
        ...nextState.completedQuests.filter((id) => !previous.completedQuests.includes(id)),
      ]),
    ];

    const committedState: FamilyHouseState = { ...nextState, fields };
    this.#state = committedState;
    this.#cue = Object.freeze({});
    const encodedFlag = encodeLocalHouseFlag(rawFlag, committedState, ledger);
    void persistWorldFlags({
      store,
      engine,
      clock,
      worldFlags: { [FAMILY_HOUSE_FLAG]: encodedFlag },
    }).catch(() => {});
    if (engine.state.currentRoomId !== committedState.room) {
      engine.dispatch({
        type: 'travelTo',
        buildingId: 'family_house',
        roomId: committedState.room,
      });
    }
    this.notify();
  }
}

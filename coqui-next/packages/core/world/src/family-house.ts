import { slotForStep, type HouseTurns, type SpeechResult, type TownDialogueRule, type TownPack, type TownRoomDoorway } from '@coqui/contracts';
import { ownValue, strings } from './data';
import {
  FAMILY_HOUSE_ROOMS, HOUSE_DRAWS, houseQuestId, houseQuestNumber,
  type FamilyHouseRoom, type FamilyHouseStep, type HouseDraw,
} from './family-house-steps';
import {
  FAMILY_HOUSE_GRAPH, type FamilyHouseGraph, type FamilyHouseStepSpec, type HouseChoice, type HouseEdge,
  type HousePhase, type HouseTrigger,
} from './family-house-table';
import { HOUSE_NOW_YOU, matchHouseSpeech } from './family-house-turns';
import { DEFAULT_MIN_SPEECH_CONFIDENCE } from './interaction';

export interface FamilyHouseContent {
  readonly houseTurns: HouseTurns;
  /** Clips that really exist, identified by the host's asset inventory. */
  readonly availableRecordings: ReadonlySet<string>;
  /** Script-controlled props hit by the room renderer, in addition to pack touch areas. */
  readonly scriptedPropIds: Readonly<Partial<Record<FamilyHouseRoom, ReadonlySet<string>>>>;
}

export interface FamilyHouseContext extends FamilyHouseContent {
  readonly pack: TownPack;
  readonly gender: 'boy' | 'girl';
  readonly speechEnabled: boolean;
  readonly canSpeak: (itemId: string) => boolean;
  readonly mouthAttempts: (itemId: string) => number;
  readonly minSpeechConfidence?: number;
  readonly graph?: FamilyHouseGraph;
}

export interface FamilyHousePlayback {
  readonly beat: string;
  readonly lineKey: string;
  readonly clipId: string;
  readonly speakerId: string;
}

export interface FamilyHouseState {
  readonly step: FamilyHouseStep;
  readonly room: FamilyHouseRoom;
  readonly phase: HousePhase;
  readonly beats: readonly string[];
  readonly heldItemId: string | null;
  readonly heldPropId: string | null;
  readonly heldLiquidId: string | null;
  readonly heldCanDrink: boolean;
  readonly provenNeeds: readonly string[];
  readonly completedQuests: readonly string[];
  readonly fields: Readonly<Record<string, unknown>>;
}

export type FamilyHouseInput =
  | { readonly kind: 'prop' | 'npc' | 'door'; readonly id: string }
  | { readonly kind: 'useHeld' | 'timeout' | 'speechUnavailable' }
  | { readonly kind: 'choice'; readonly option: HouseChoice }
  | { readonly kind: 'speech'; readonly result: SpeechResult }
  | { readonly kind: 'played'; readonly lineKey: string; readonly clipId: string };

export interface FamilyHouseTransition {
  readonly state: FamilyHouseState;
  readonly met: readonly string[];
  readonly check: { readonly itemId: string; readonly passed: boolean } | null;
  readonly spoken: string | null;
  readonly turnUsed: string | null;
  /** The step that handled the input if settling interrupted audio changed the step first. */
  readonly actionStep?: FamilyHouseStep;
}

export interface FamilyHouseEntropy {
  readonly draw: HouseDraw;
  readonly ballsSwapped: boolean;
}

type HouseEvent = FamilyHouseInput | { readonly kind: 'sleep' } | { readonly kind: 'arrive' } | { readonly kind: 'finish' };

const houseRules = new WeakMap<TownPack, ReadonlyMap<string, TownDialogueRule>>();

function beatRules(pack: TownPack): ReadonlyMap<string, TownDialogueRule> {
  const cached = houseRules.get(pack);
  if (cached !== undefined) return cached;
  const rules = new Map<string, TownDialogueRule>();
  for (const rule of pack.dialogueRules) {
    const key = rule.criteria['beat'];
    if (rule.criteria['quest'] === 'house_v4' && rule.criteria['room'] === 'family_house_v4' &&
        typeof key === 'string' && !rules.has(key)) rules.set(key, rule);
  }
  houseRules.set(pack, rules);
  return rules;
}

export function familyHouseBeat(context: FamilyHouseContext, beat: string): FamilyHousePlayback | null {
  const rules = beatRules(context.pack);
  const rule = rules.get(`${beat}_${context.gender}`) ?? rules.get(beat);
  if (rule?.clipId == null || !context.availableRecordings.has(rule.clipId)) return null;
  const speakerId = rule.criteria['speaker'];
  const lineKey = rule.criteria['beat'];
  return typeof speakerId === 'string' && typeof lineKey === 'string'
    ? { beat, lineKey, clipId: rule.clipId, speakerId } : null;
}

export function familyHouseHasTarget(context: FamilyHouseContext, room: FamilyHouseRoom, trigger: HouseTrigger): boolean {
  return !('ids' in trigger) || trigger.ids.every((id) => houseTargetExists(context, room, trigger.kind, id));
}

function houseTargetExists(context: FamilyHouseContext, room: FamilyHouseRoom, kind: 'prop' | 'npc' | 'door', id: string): boolean {
  const layout = ownValue(context.pack.rooms, room);
  if (layout === undefined) return false;
  switch (kind) {
    case 'prop':
      return context.scriptedPropIds[room]?.has(id) === true ||
        layout.touchAreas.some((area) => area.id === id || area.propId === id);
    case 'npc':
      return ownValue(context.pack.npcs, id) !== undefined;
    case 'door':
      return houseDoors(context, room).some((doorway) => doorway.id === id &&
        (id !== 'door_to_living' || doorway.targetRoomId === FAMILY_HOUSE_ROOMS.living));
  }
}

export function houseDoors(context: FamilyHouseContext, room: FamilyHouseRoom): readonly TownRoomDoorway[] {
  return ownValue(context.pack.rooms, room)?.doorways.filter((door) => door.targetKind === 'room' &&
    isFamilyHouseRoom(door.targetRoomId) && context.pack.rooms[door.targetRoomId]?.buildingId === 'family_house') ?? [];
}

export function isFamilyHouseRoom(value: unknown): value is FamilyHouseRoom {
  return Object.values(FAMILY_HOUSE_ROOMS).some((id) => id === value);
}

export function nextFamilyHouseDoor(
  context: FamilyHouseContext, from: FamilyHouseRoom, to: FamilyHouseRoom,
): TownRoomDoorway | null {
  if (from === to) return null;
  const visited = new Set<FamilyHouseRoom>([from]);
  const queue = houseDoors(context, from).map((door) => ({ room: door.targetRoomId, first: door }));
  for (const node of queue) {
    if (!isFamilyHouseRoom(node.room) || visited.has(node.room)) continue;
    if (node.room === to) return node.first;
    visited.add(node.room);
    for (const door of houseDoors(context, node.room)) queue.push({ room: door.targetRoomId, first: node.first });
  }
  return null;
}

function spec(context: FamilyHouseContext, step: FamilyHouseStep): FamilyHouseStepSpec {
  return (context.graph ?? FAMILY_HOUSE_GRAPH)[step];
}

function ballRound(step: FamilyHouseStep, draw: unknown): { round: '6' | '7' | '8'; big: boolean } | null {
  switch (step) {
    case 'q12Ball1': return { round: '6', big: draw === 'GG' || draw === 'GP' };
    case 'q12Ball2': return { round: '7', big: draw === 'GG' || draw === 'PG' };
    case 'q12Ball3': return { round: '8', big: draw === 'PP' };
    default: return null;
  }
}

export function familyHousePrompt(context: FamilyHouseContext, step: FamilyHouseStep, fields: FamilyHouseState['fields']): readonly string[] {
  const ball = ballRound(step, fields['q12Draw']);
  return ball === null ? spec(context, step).prompt ?? [] : [`q12_${ball.round}_u${ball.big ? '1' : '2'}`];
}

export function initialFamilyHouseState(
  room: FamilyHouseRoom = FAMILY_HOUSE_ROOMS.front,
): FamilyHouseState {
  return {
    step: 'q0SayMami', room, phase: 'task', beats: [],
    heldItemId: null, heldLiquidId: null, heldPropId: null, heldCanDrink: false,
    provenNeeds: [], completedQuests: [], fields: {
      porchDoor: 'closed', porchShutters: 'closed', kitchenGuineo: 'on_table', guineoBunch: 0, lap: 1,
    },
  };
}

export function familyHouseHeld(itemId: string | null, canDrink = false) {
  const liquid = itemId === 'item_water' ? 'water' : itemId === 'item_juice' ? 'juice' : null;
  return {
    heldItemId: itemId, heldPropId: liquid === null ? itemId : `porch_${liquid}_glass_full`,
    heldLiquidId: liquid, heldCanDrink: itemId !== null && canDrink,
  };
}

function matches(on: HouseTrigger, event: HouseEvent): boolean {
  if (on.kind !== event.kind) return false;
  if ('ids' in on) return 'id' in event && on.ids.includes(event.id);
  if (on.kind === 'choice') return event.kind === 'choice' && on.option === event.option;
  return true;
}

function liveTurn(context: FamilyHouseContext, state: FamilyHouseState): boolean {
  if (!context.speechEnabled || state.fields['houseSpeechClosed'] === true) return false;
  if (state.step === 'q0SayMami') return true;
  const slot = slotForStep(context.houseTurns, state.step);
  return slot !== null && state.fields['firstHouseVisitDone'] === true &&
    strings(state.fields['lapPlan']).includes(slot.id) && slot.options.every((option) => context.canSpeak(option.coreItemId));
}

export function familyHouseCanSpeak(context: FamilyHouseContext, state: FamilyHouseState): boolean {
  return state.phase === 'turn' && state.beats.length === 0 && liveTurn(context, state);
}

function applyEdge(
  context: FamilyHouseContext, state: FamilyHouseState, edge: HouseEdge, entropy: FamilyHouseEntropy,
): FamilyHouseState {
  const step = edge.next ?? state.step;
  const movedStep = step !== state.step;
  const phase = edge.phase ?? (movedStep ? spec(context, step).startIn ?? 'task' : state.phase);
  const next = { ...state.fields, ...edge.set };
  const held = edge.held === undefined ? null : familyHouseHeld(edge.held, edge.canUseHeld);
  if (held !== null) {
    if (state.heldLiquidId !== null) next[state.heldLiquidId === 'water' ? 'porchTableWater' : 'porchTableJuice'] = 'shown';
    if (held.heldLiquidId != null) next[held.heldLiquidId === 'water' ? 'porchTableWater' : 'porchTableJuice'] = 'hidden';
  }
  if (edge.drawOnArrival === true && !HOUSE_DRAWS.some((draw) => draw === next['q12Draw'])) {
    next['q12Draw'] = entropy.draw;
    next['patioBallsSwapped'] = entropy.ballsSwapped;
  }
  if (state.step === 'q10PickGuineo' || (state.step === 'q13NeedHungry' && next['kitchenGuineo'] === 'offered')) {
    const bunch = next['guineoBunch'];
    if (typeof bunch === 'number') next['guineoBunch'] = Math.max(0, bunch - 1);
  }
  if (movedStep) {
    next['helpShown'] = false;
    next['turnMissCount'] = 0;
    next['turnRedirectUsed'] = false;
    next['houseSpeechClosed'] = false;
    next['doorMode'] = spec(context, step).doorway ?? 'quiet';
    next['doorTargetRoomId'] = spec(context, step).doorway === undefined ? null : spec(context, step).room;
  }
  const quest = houseQuestNumber(state.step);
  const completed = (movedStep && (quest !== houseQuestNumber(step) || step === 'q15Done'))
    ? [...new Set([...state.completedQuests, houseQuestId(quest)])] : state.completedQuests;
  const continuedBananas = state.step === 'q9EatSecondGuineo' && step === 'q10PickGuineo';
  const beats = [...edge.beats ?? [], ...(continuedBananas ? ['q10_1_u1'] : []),
    ...movedStep ? familyHousePrompt(context, step, next) : []];
  return {
    ...state, ...held, step, phase, beats, fields: next, completedQuests: completed,
    provenNeeds: edge.need === undefined ? state.provenNeeds : [...new Set([...state.provenNeeds, edge.need])],
  };
}

function allowedEdge(state: FamilyHouseState, edge: HouseEdge): boolean {
  return state.phase === (edge.from ?? 'task') &&
    (edge.requireHeld === undefined || edge.requireHeld === state.heldItemId) &&
    (edge.draws === undefined || edge.draws.some((draw) => draw === state.fields['q12Draw'])) &&
    Object.entries(edge.when ?? {}).every(([key, value]) => state.fields[key] === value);
}

export function activeFamilyHouseDoorTarget(context: FamilyHouseContext, state: FamilyHouseState): string | null {
  const current = spec(context, state.step);
  if (state.room !== current.room) return nextFamilyHouseDoor(context, state.room, current.room)?.id ?? null;
  const edge = current.edges.find((edge) => edge.on.kind === 'door' && allowedEdge(state, edge));
  return edge?.on.kind === 'door' ? edge.on.ids[0] ?? null : null;
}

function transition(
  state: FamilyHouseState, met: readonly string[] = [], check: FamilyHouseTransition['check'] = null, spoken: string | null = null,
  turnUsed: string | null = null,
): FamilyHouseTransition {
  return { state, met, check, spoken, turnUsed };
}

function assisted(state: FamilyHouseState, beat: string, fields: FamilyHouseState['fields'] = {}): FamilyHouseTransition {
  return transition({ ...state, beats: [beat], fields: { ...state.fields, ...fields, helpShown: true } });
}

function applyAction(
  context: FamilyHouseContext, state: FamilyHouseState, event: HouseEvent, entropy: FamilyHouseEntropy,
  spokenOption = false,
): FamilyHouseTransition | null {
  const current = spec(context, state.step);
  if ('id' in event && !houseTargetExists(context, state.room, event.kind, event.id)) return null;
  const inRoom = state.room === current.room;
  const candidate = (inRoom || (state.step === 'q15CheckAbre' && event.kind === 'finish' && state.room === FAMILY_HOUSE_ROOMS.living))
    ? current.edges.find((edge) => matches(edge.on, event) && allowedEdge(state, edge)) : undefined;
  if (candidate !== undefined) {
    if (candidate.next !== undefined && !Object.hasOwn(context.graph ?? FAMILY_HOUSE_GRAPH, candidate.next)) return null;
    if (event.kind === 'useHeld' && !state.heldCanDrink) return null;
    const optionModel = event.kind === 'choice' && !spokenOption
      ? slotForStep(context.houseTurns, state.step)?.modelLineKeys[event.option] : undefined;
    const edge = optionModel === undefined ? candidate : { ...candidate, beats: [optionModel, ...candidate.beats ?? []] };
    const next = applyEdge(context, state, edge, entropy);
    const choiceItem = event.kind === 'choice' ? slotForStep(context.houseTurns, state.step)?.options.find(
      (option) => option.id === event.option,
    )?.coreItemId : undefined;
    // The ball game explicitly cancels a check on a wrong throw. Other
    // assisted checks still resolve, but the answer is a miss.
    const cancelled = (state.step === 'q12Ball1' && state.fields['q12Ball1WrongCancelled'] === true) ||
      (state.step === 'q12Ball2' && state.fields['q12Ball2WrongCancelled'] === true);
    const check = cancelled || edge.check === undefined ? null
      : { itemId: edge.check, passed: state.fields['helpShown'] !== true };
    const met = [...edge.met ?? [], ...(choiceItem === undefined ? [] : [choiceItem]), ...edge.check === undefined ? [] : [edge.check]];
    return transition(next, met, check, null, event.kind === 'choice'
      ? slotForStep(context.houseTurns, state.step)?.id ?? null : null);
  }
  if (event.kind === 'door' && !inRoom && state.phase === 'task') {
    const expected = nextFamilyHouseDoor(context, state.room, current.room);
    if (expected?.id !== event.id || !isFamilyHouseRoom(expected.targetRoomId)) {
      return current.help === undefined ? null : assisted(state, current.help, { doorMode: 'guided', doorWasHelped: true });
    }
    const room = expected.targetRoomId;
    const entered = {
      ...state, room, fields: {
        ...state.fields, lastEnteredRoomId: room, playerSeatId: null, playerSeatRoomId: null,
        visitedRooms: [...new Set([...strings(state.fields['visitedRooms']), room])],
      },
    };
    if (room !== current.room) {
      if (room === FAMILY_HOUSE_ROOMS.living && state.step === 'q13GoBath') return transition({ ...entered, beats: ['q13_1_u2'] });
      return transition(entered);
    }
    return applyAction(context, entered, { kind: 'arrive' }, entropy) ?? transition(entered);
  }
  if (!inRoom && event.kind !== 'timeout') return null;
  const wrong = current.wrong?.find(({ on }) => matches(on, event));
  if (wrong !== undefined) return assisted(state, wrong.beat);
  const ball = ballRound(state.step, state.fields['q12Draw']);
  if (ball !== null && event.kind === 'prop' && ['patio_ball_big', 'patio_ball_small'].includes(event.id)) {
    return assisted(state, `q12_${ball.round}_h${ball.big ? '1' : '2'}`, ball.round !== '8'
      ? { q12Ball2WrongCancelled: true, ...(ball.round === '6' ? { q12Ball1WrongCancelled: true } : {}) } : {});
  }
  if (event.kind === 'timeout' && state.phase === 'task' && current.help !== undefined) {
    const beat = state.step === 'q15NeedMessySelf' && inRoom ? 'q15_3_h2' : current.help;
    return assisted(state, beat, inRoom ? {} : { doorMode: 'guided', doorWasHelped: true });
  }
  return null;
}

function startTurn(context: FamilyHouseContext, state: FamilyHouseState, turn: NonNullable<FamilyHouseStepSpec['turn']>): FamilyHouseState {
  const slot = slotForStep(context.houseTurns, state.step);
  const live = liveTurn(context, state);
  switch (turn.kind) {
    case 'tutorial':
      return { ...state, phase: live ? 'turn' : 'resolve', beats: live ? ['q00_1_u2'] : [] };
    case 'choice':
    case 'elige':
      return { ...state, phase: 'turn' };
    case 'plain': {
      const model = slot?.modelLineKeys['plain'];
      if (model === undefined) return state; // A missing slot/model is a content error.
      if (!live) return { ...state, phase: 'resolve', beats: [model, ...turn.after ?? []] };
      const item = slot?.options[0]?.coreItemId;
      return { ...state, phase: 'turn', beats: item !== undefined && context.mouthAttempts(item) === 0 ? [model, HOUSE_NOW_YOU] : [] };
    }
  }
}

function settle(
  context: FamilyHouseContext, state: FamilyHouseState, entropy: FamilyHouseEntropy,
): FamilyHouseTransition {
  const current = spec(context, state.step);
  if (state.beats.length !== 0) return transition(state);
  if (state.phase === 'intro' && current.turn !== undefined) {
    const started = startTurn(context, state, current.turn);
    return started === state ? transition(state) : settle(context, started, entropy);
  }
  if (state.phase === 'turn' && !liveTurn(context, state) &&
      (current.turn?.kind === 'plain' || current.turn?.kind === 'tutorial')) {
    return endPlain(context, state, entropy, null, true);
  }
  if (state.phase !== 'resolve') return transition(state);
  if (state.step === 'q15CheckAbre') {
    const door = nextFamilyHouseDoor(context, state.room, FAMILY_HOUSE_ROOMS.living);
    if (state.room !== FAMILY_HOUSE_ROOMS.living &&
        (door?.id !== 'door_to_living' || door.targetRoomId !== FAMILY_HOUSE_ROOMS.living)) return transition(state);
    const moved = applyAction(context, state, { kind: 'finish' }, entropy);
    return moved === null ? transition(state) : transition({ ...moved.state, room: FAMILY_HOUSE_ROOMS.living });
  }
  return applyAction(context, state, { kind: 'finish' }, entropy) ?? transition(state);
}

function endPlain(
  context: FamilyHouseContext, state: FamilyHouseState, entropy: FamilyHouseEntropy, spoken: string | null, assistedTurn: boolean,
): FamilyHouseTransition {
  const turn = spec(context, state.step).turn;
  const slot = slotForStep(context.houseTurns, state.step);
  const model = state.step === 'q0SayMami' ? assistedTurn ? 'q00_1_h2' : 'q00_1_u3'
    : assistedTurn ? slot?.modelLineKeys['plain'] : undefined;
  const next = settle(context, { ...state, phase: 'resolve', beats: [...model === undefined ? [] : [model], ...turn?.after ?? []] }, entropy);
  return { ...next, spoken, turnUsed: slot?.id ?? null };
}

function handleTurn(
  context: FamilyHouseContext, state: FamilyHouseState, input: FamilyHouseInput, entropy: FamilyHouseEntropy,
): FamilyHouseTransition | null {
  if (state.phase !== 'turn') return null;
  const turn = spec(context, state.step).turn;
  const elige = turn?.kind === 'elige';
  if (input.kind === 'timeout' || input.kind === 'speechUnavailable') {
    if (elige && !liveTurn(context, state)) return null;
    if (elige) return transition({ ...state, fields: { ...state.fields, houseSpeechClosed: true } });
    return turn?.kind === 'choice' ? null : endPlain(context, state, entropy, null, true);
  }
  if (input.kind !== 'speech' || !liveTurn(context, state)) return null;
  const match = matchHouseSpeech(context.pack, context.houseTurns, state.step, input.result,
    context.minSpeechConfidence ?? DEFAULT_MIN_SPEECH_CONFIDENCE);
  switch (match.kind) {
    case 'unusable': return null;
    case 'choice': {
      const chosen = applyAction(context, state, { kind: 'choice', option: match.option }, entropy, true);
      return chosen === null ? null : { ...chosen, spoken: match.itemId, turnUsed: slotForStep(context.houseTurns, state.step)?.id ?? null };
    }
    case 'plain': return endPlain(context, state, entropy, match.itemId, false);
    case 'redirect':
      if (state.fields['turnRedirectUsed'] !== true) {
        return transition({ ...state, beats: [match.beat], fields: { ...state.fields, turnRedirectUsed: true } });
      }
      break;
    case 'miss': break;
  }
  if (state.fields['turnMissCount'] === 1) {
    if (elige) return transition({ ...state, fields: { ...state.fields, houseSpeechClosed: true } });
    return endPlain(context, state, entropy, null, true);
  }
  return transition({
    ...state, beats: elige ? [] : [state.step === 'q0SayMami' ? 'q00_1_h1' : HOUSE_NOW_YOU],
    fields: { ...state.fields, turnMissCount: 1 },
  });
}

function settleAction(
  context: FamilyHouseContext, action: FamilyHouseTransition, entropy: FamilyHouseEntropy,
): FamilyHouseTransition {
  if (action.state.beats.length > 0) return action;
  const settled = settle(context, action.state, entropy);
  return { ...action, state: settled.state, met: [...action.met, ...settled.met] };
}

function interruptFamilyHouseBeats(
  context: FamilyHouseContext, state: FamilyHouseState, input: FamilyHouseInput, entropy: FamilyHouseEntropy,
): FamilyHouseTransition | null {
  if (input.kind !== 'prop' && input.kind !== 'npc' && input.kind !== 'door' &&
      input.kind !== 'choice' && input.kind !== 'useHeld') return null;
  if (state.phase === 'turn' && liveTurn(context, state)) return null;

  const settled = settle(context, { ...state, beats: [] }, entropy);
  if (settled.state.phase === 'turn' && settled.state.beats.length > 0) return null;
  const ready = { ...settled.state, beats: [] };
  const action = applyAction(context, ready, input, entropy);
  if (action === null) return null;
  // Judge the tap against the settled state so a hint or replay cannot claim progress made by settling.
  const next = action.state;
  if (next.step === ready.step && next.phase === ready.phase && next.heldItemId === ready.heldItemId &&
      next.room === ready.room) return null;

  const result = settleAction(context, action, entropy);
  const enteredElige = state.phase !== 'turn' && ready.phase === 'turn' &&
    spec(context, ready.step).turn?.kind === 'elige' && (input.kind === 'npc' || input.kind === 'prop');
  const eligeSlot = enteredElige ? slotForStep(context.houseTurns, ready.step)?.id : undefined;
  return {
    ...result, met: [...settled.met, ...result.met],
    check: result.check ?? settled.check, spoken: result.spoken ?? settled.spoken,
    turnUsed: result.turnUsed ?? eligeSlot ?? settled.turnUsed,
    ...(ready.step === state.step ? {} : { actionStep: ready.step }),
  };
}

export function reduceFamilyHouse(
  context: FamilyHouseContext, state: FamilyHouseState, input: FamilyHouseInput, entropy: FamilyHouseEntropy = { draw: 'GP', ballsSwapped: false },
): FamilyHouseTransition | null {
  if (state.step === 'q15Done') return null;
  const waiting = state.beats[0];
  if (waiting !== undefined) {
    if (input.kind !== 'played') return interruptFamilyHouseBeats(context, state, input, entropy);
    const playback = familyHouseBeat(context, waiting);
    if (playback === null || input.lineKey !== playback.lineKey || input.clipId !== playback.clipId) return null;
    return settle(context, { ...state, beats: state.beats.slice(1) }, entropy);
  }
  if (input.kind === 'played') return null;
  const action = (['speech', 'timeout', 'speechUnavailable'].includes(input.kind)
    ? handleTurn(context, state, input, entropy) : null) ?? applyAction(context, state, input, entropy);
  return action === null ? null : settleAction(context, action, entropy);
}

/** The host must commit a real day advance before reporting sleep as landed. */
export function finishFamilyHouseSleep(
  context: FamilyHouseContext, state: FamilyHouseState, fromDay: number, townDay: number,
): FamilyHouseTransition | null {
  if (townDay <= fromDay || state.beats.length !== 0 || state.step !== 'q15SleepBed') return null;
  return applyAction(context, state, { kind: 'sleep' }, { draw: 'GP', ballsSwapped: false });
}

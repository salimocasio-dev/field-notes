import { normalizeConfidence, slotForStep, topGuess, type HouseTurns, type QuestDoorwayMode, type SpeechResult, type TownPack } from '@coqui/contracts';
import { familyHouseHeld, isFamilyHouseRoom, type FamilyHouseInput } from './family-house';
import type { FamilyHouseView } from './family-house-session';
import { FAMILY_HOUSE_STEPS, houseQuestNumber, type FamilyHouseRoom, type FamilyHouseStep } from './family-house-steps';
import type { HouseChoice } from './family-house-table';
import { matchHouseSpeech } from './family-house-turns';
import { DEFAULT_MIN_SPEECH_CONFIDENCE } from './interaction';
import { isFamilyHouseQuest, type CompileQuestInput, type FamilyHouseQuestCues } from './quest-definition';
import { compileQuest, type QuestSnapshot } from './quest-machine';
import type { QuestEvent, QuestState } from './quest-model';
import { ownValue } from './quest-state';

interface HouseSpeechTurn {
  readonly step: FamilyHouseStep;
  readonly turnSlotId: string;
  readonly optionIds: readonly string[];
}

interface SpeechTurnState {
  readonly key: string;
  readonly opened: boolean;
  readonly missed: boolean;
  readonly redirected: boolean;
  readonly closed: boolean;
}

function readSpeechTurn(value: unknown): SpeechTurnState | null {
  if (value == null) return null;
  if (typeof value !== 'object' || !('key' in value) || typeof value.key !== 'string' ||
      !('opened' in value) || typeof value.opened !== 'boolean' ||
      !('missed' in value) || typeof value.missed !== 'boolean' ||
      !('redirected' in value) || typeof value.redirected !== 'boolean' ||
      !('closed' in value) || typeof value.closed !== 'boolean') {
    throw new TypeError('Expected saved Family House speech turn');
  }
  return { key: value.key, opened: value.opened, missed: value.missed, redirected: value.redirected, closed: value.closed };
}

export interface DeclarativeFamilyHouseOptions {
  readonly mapStep?: (questId: string, stepId: string) => FamilyHouseStep;
  readonly mapRoom?: (roomId: string) => FamilyHouseRoom;
  readonly mapHeldItem?: (propId: string) => string;
  readonly speechAvailable?: boolean;
  readonly quietMode?: boolean;
  readonly cues?: FamilyHouseQuestCues;
  readonly recognizer?: {
    readonly pack: TownPack;
    readonly houseTurns: HouseTurns;
    readonly minConfidence?: number;
  };
  /** Trusted recognizer integration. Return an option only for a recognized choice. */
  readonly matchSpeech?: (
    result: SpeechResult, turn: HouseSpeechTurn,
  ) => { readonly optionId?: string } | null;
  /** Host day counter, read both when the bed is tapped and after the host sleeps. */
  readonly getTownDay?: () => number;
  readonly sleep?: () => void;
}

export interface DeclarativeFamilyHouseView extends FamilyHouseView {
  readonly doorway: QuestDoorwayMode;
  readonly waitMilliseconds: number | null;
  readonly lineKey: string | null;
}

const houseChoice = (optionId: string): optionId is HouseChoice => optionId === 'yes' || optionId === 'no';

function sameContext(a: QuestState, b: QuestState): boolean {
  return (Object.keys(a) as (keyof QuestState)[]).every((key) => a[key] === b[key]);
}

/** Projects a compiled quest onto the Family House host interface. */
export class DeclarativeFamilyHouseAdapter {
  readonly #runtime: ReturnType<typeof compileQuest>;
  #snapshot: QuestSnapshot;
  #cue: object = Object.freeze({});
  #quietMode: boolean;
  #speechAvailable: boolean;
  #sleepFromTownDay: number | null = null;
  #speechTurn: SpeechTurnState | null = null;

  constructor(input: CompileQuestInput, private readonly options: DeclarativeFamilyHouseOptions = {}) {
    this.#runtime = compileQuest(options.cues === undefined ? input : { ...input, houseCues: options.cues });
    this.#snapshot = this.#runtime.initial();
    this.#quietMode = options.quietMode ?? false;
    this.#speechAvailable = options.speechAvailable ?? false;
    this.settleSpeech();
  }

  get snapshot(): QuestSnapshot { return this.#snapshot; }
  get active(): boolean { return this.#runtime.view(this.#snapshot).outcome === 'active'; }

  private invalidateCue(): void { this.#cue = Object.freeze({}); }

  private commit(event: QuestEvent, from = this.#snapshot): boolean {
    const next = this.#runtime.step(from, event);
    if (sameContext(from.context, next.context)) return false;
    // A distractor must never consume the response that is still playing.
    if (from !== this.#snapshot && (next.context.feedback?.kind === 'hint' || next.context.feedback?.kind === 'help')) return false;
    const wasSleeping = this.#snapshot.context.sleep !== null;
    this.#snapshot = next;
    if (next.context.sleep === null) this.#sleepFromTownDay = null;
    else if (!wasSleeping) this.#sleepFromTownDay = this.options.getTownDay?.() ?? null;
    this.invalidateCue();
    return true;
  }

  private objective(snapshot = this.#snapshot) {
    return this.#runtime.objectives(snapshot).find((objective) => objective.kind === 'step');
  }

  // The previous reaction can still be playing when the learner taps the next
  // target. Only a successful action commits this preview. Keep live turns,
  // waits and host-confirmed sleep behind their normal playback boundary.
  private tapSnapshot(): QuestSnapshot {
    if (this.#snapshot.context.dialogue === null) return this.#snapshot;
    const response = this.#runtime.view(this.#snapshot).playback;
    if (response?.kind !== 'response' || !isFamilyHouseQuest(response.questId)) return this.#snapshot;
    const ready = this.#runtime.afterResponse(this.#snapshot);
    const target = this.objective(ready);
    if (target === undefined || ready.context.sleep !== null || target.trigger.kind === 'speech' ||
        target.trigger.kind === 'wait' || (this.micReady && target.trigger.kind === 'choice' && target.trigger.speech !== null)) {
      return this.#snapshot;
    }
    return ready;
  }

  private get micReady(): boolean {
    return this.#speechAvailable && !this.#quietMode &&
      (this.options.matchSpeech !== undefined || this.options.recognizer !== undefined);
  }

  private turn() {
    const objective = this.objective();
    if (objective === undefined || objective.targetRoomId !== this.#snapshot.context.roomId) return null;
    const { trigger } = objective;
    const speech = trigger.kind === 'choice' ? trigger.speech : trigger.kind === 'speech' ? trigger : null;
    if (speech === null) return null;
    return {
      key: JSON.stringify([objective.questId, objective.stepId]),
      ...speech,
      optionIds: trigger.kind === 'choice' ? trigger.options.map(({ optionId }) => optionId) : [],
    };
  }

  private settleSpeech(): void {
    for (;;) {
      if (this.#runtime.view(this.#snapshot).playback !== null) return;
      const turn = this.turn();
      if (turn === null) {
        this.#speechTurn = null;
        return;
      }
      const state = this.#speechTurn?.key === turn.key ? this.#speechTurn
        : { key: turn.key, opened: false, missed: false, redirected: false, closed: false };
      this.#speechTurn = state;
      if (!this.micReady && turn.optionIds.length === 0) {
        if (this.commit({ type: 'speechUnavailable', turnSlotId: turn.turnSlotId })) continue;
        return;
      }
      if (this.micReady && !state.closed && !state.opened) {
        this.#speechTurn = { ...state, opened: true };
        this.commit({ type: 'speechCue', turnSlotId: turn.turnSlotId, cue: 'opening' });
      }
      return;
    }
  }

  private assistSpeech(): boolean {
    const turn = this.turn();
    const state = this.#speechTurn;
    if (turn === null || state === null || state.closed) return false;
    if (turn.optionIds.length === 0) return this.commit({ type: 'speechUnavailable', turnSlotId: turn.turnSlotId });
    this.#speechTurn = { ...state, closed: true };
    this.invalidateCue();
    return true;
  }

  setSpeechAvailable(available: boolean): void {
    if (available === this.#speechAvailable) return;
    this.#speechAvailable = available;
    this.invalidateCue();
    this.settleSpeech();
  }

  setQuietMode(quietMode: boolean): void {
    if (quietMode === this.#quietMode) return;
    this.#quietMode = quietMode;
    this.invalidateCue();
    this.settleSpeech();
  }

  view(): DeclarativeFamilyHouseView | null {
    const { context } = this.#snapshot;
    const world = this.#runtime.view(this.#snapshot);
    const ready = this.tapSnapshot();
    const objective = this.objective(ready);
    const pending = world.playback;
    const active = ready !== this.#snapshot ? objective : pending ?? objective ?? world.quests.find(({ status }) => status === 'active');
    const stepId = active?.stepId;
    const room = this.options.mapRoom?.(world.roomId) ?? (isFamilyHouseRoom(world.roomId) ? world.roomId : undefined);
    const step = world.outcome === 'completed' ? 'q15Done' : stepId == null || active === undefined ? undefined
      : this.options.mapStep?.(active.questId, stepId) ?? FAMILY_HOUSE_STEPS.find((id) => id === stepId) ??
        FAMILY_HOUSE_STEPS.find((id) => stepId.startsWith(`${id}_`));
    if (room === undefined || step === undefined) return null;
    const events = this.#runtime.enabledEvents(ready);
    const playing = pending?.canAdvance === true ? pending : null;
    const lineKey = playing === null ? null : JSON.stringify([playing.questId, playing.stepId, playing.kind, playing.lineIndex]);
    const clipId = playing?.line.audioClipId ?? null;
    const speakerId = playing?.line.speakerId ?? null;
    const playback = lineKey !== null && clipId !== null && speakerId !== null
      ? { beat: lineKey, lineKey, clipId, speakerId } : null;
    const prop = events.find((event) => event.type === 'useHeld')?.propId ?? ready.context.heldPropIds[0];
    const heldField = ownValue(ready.context.fields, 'heldItemId');
    const item = typeof heldField === 'string' ? heldField : prop === undefined ? null
      : this.options.mapHeldItem?.(prop) ?? (prop === 'porch_water_glass_full' ? 'item_water'
        : prop === 'porch_juice_glass_full' ? 'item_juice' : prop);
    const held = familyHouseHeld(item, events.some((event) => event.type === 'useHeld'));
    const waitMilliseconds = playing === null && context.sleep === null ? context.wait?.remainingMs ?? null : null;
    const canSpeak = playing === null && this.micReady && this.#speechTurn?.closed !== true &&
      events.some(({ type }) => type === 'speechRecognized');
    return {
      cue: this.#cue, step, quest: houseQuestNumber(step), room, playback, lineKey,
      missingBeat: playback === null ? lineKey : null,
      ...held,
      provenNeeds: context.provenNeeds, completedQuests: this.#runtime.completedQuestIds(this.#snapshot),
      choices: playing === null ? events.flatMap((event) =>
        event.type === 'choice' && houseChoice(event.optionId) ? [event.optionId] : []) : [],
      canSpeak,
      doorTarget: objective === undefined ? null : this.#runtime.doorTarget(ready, objective),
      doorway: objective?.doorway ?? 'guided',
      waitsForTimeout: playing === null && (waitMilliseconds !== null || canSpeak || events.some(({ type }) => type === 'idleTimeout')),
      waitMilliseconds,
      needsSleep: context.sleep?.roomId === world.roomId,
    };
  }

  private recognize(result: SpeechResult, view: DeclarativeFamilyHouseView): boolean {
    const turn = this.turn();
    const state = this.#speechTurn;
    const transcript = topGuess(result);
    const config = this.options.recognizer;
    const confidence = normalizeConfidence(result.confidence);
    const minimum = config?.minConfidence ?? DEFAULT_MIN_SPEECH_CONFIDENCE;
    if (turn === null || state === null || !view.canSpeak || result.error !== null ||
        transcript === null || !/\p{L}/u.test(transcript) || (confidence !== null && confidence < minimum)) return false;
    const recognize = (optionId?: string): boolean => this.commit({
      type: 'speechRecognized', turnSlotId: turn.turnSlotId, ...(optionId === undefined ? {} : { optionId }),
    });
    const miss = (): boolean => {
      if (state.missed) return this.assistSpeech();
      this.#speechTurn = { ...state, missed: true };
      this.invalidateCue();
      if (turn.optionIds.length === 0) this.commit({
        type: 'speechCue', turnSlotId: turn.turnSlotId,
        cue: turn.turnKind === 'tutorial' ? 'firstMiss' : 'retry',
      });
      return true;
    };
    if (this.options.matchSpeech !== undefined) {
      const match = this.options.matchSpeech(result, { step: view.step, turnSlotId: turn.turnSlotId, optionIds: turn.optionIds });
      return match === null ? miss() : recognize(match.optionId);
    }
    if (config === undefined) return false;
    const slot = slotForStep(config.houseTurns, view.step);
    if (view.step !== 'q0SayMami' && slot?.id !== turn.turnSlotId) return false;
    const match = matchHouseSpeech(config.pack, config.houseTurns, view.step, result, minimum);
    switch (match.kind) {
      case 'choice': return turn.optionIds.includes(match.option) && recognize(match.option);
      case 'plain': return turn.optionIds.length === 0 && recognize();
      case 'unusable': return false;
      case 'miss': return miss();
      case 'redirect': {
        const index = slot?.redirects.findIndex(({ replayLineKey }) => replayLineKey === match.beat) ?? -1;
        if (state.redirected || index < 0) return miss();
        this.#speechTurn = { ...state, redirected: true };
        this.invalidateCue();
        this.commit({ type: 'speechCue', turnSlotId: turn.turnSlotId, cue: { redirect: index + 1 } });
        return true;
      }
    }
  }

  private doorEvent(id: string, view: DeclarativeFamilyHouseView, from: QuestSnapshot): QuestEvent | undefined {
    const pending = this.#runtime.view(from).playback;
    if (pending?.kind === 'response' || pending?.kind === 'speech') return undefined;
    if (from !== this.#snapshot && view.doorTarget !== id) return undefined;
    const objective = this.objective(from);
    if (pending !== null && view.doorTarget !== id) return undefined;
    if (objective !== undefined && isFamilyHouseQuest(objective.questId) && view.doorTarget !== id &&
        (this.#snapshot.context.roomId !== objective.targetRoomId || objective.trigger.kind === 'enterRoom')) {
      return { type: 'idleTimeout' };
    }
    const traversals = this.#runtime.enabledEvents(from);
    if (traversals.some((event) => event.type === 'tap' && event.entityId === id)) return { type: 'tap', entityId: id };
    return { type: 'useDoor', doorId: id };
  }

  apply(cue: object, input: FamilyHouseInput): boolean {
    if (cue !== this.#cue || !this.active) return false;
    const view = this.view();
    if (view === null) return false;
    if (input.kind === 'speechUnavailable') {
      if (!this.micReady) return false;
      this.setSpeechAvailable(false);
      return true;
    }
    const from = input.kind === 'played' || input.kind === 'timeout' || input.kind === 'speech'
      ? this.#snapshot : this.tapSnapshot();
    let event: QuestEvent | undefined;
    switch (input.kind) {
      case 'prop': event = { type: 'tap', entityId: input.id }; break;
      case 'npc': {
        // A single NPC tap can be authored as talkTo, tapAny, or an option entity.
        const matching = this.#runtime.enabledEvents(from).find((candidate) =>
          (candidate.type === 'talkTo' || candidate.type === 'giveProp') && candidate.npcId === input.id);
        event = matching ?? { type: 'tap', entityId: input.id };
        break;
      }
      case 'door': event = this.doorEvent(input.id, view, from); break;
      case 'useHeld': event = this.#runtime.enabledEvents(from).find(({ type }) => type === 'useHeld'); break;
      case 'timeout':
        if (view.canSpeak) {
          if (!this.assistSpeech()) return false;
          this.settleSpeech();
          return true;
        }
        event = view.waitMilliseconds === null ? { type: 'idleTimeout' }
          : { type: 'advanceTime', milliseconds: view.waitMilliseconds };
        break;
      case 'choice': event = { type: 'choice', optionId: input.option }; break;
      case 'speech':
        if (!this.recognize(input.result, view)) return false;
        this.settleSpeech();
        return true;
      case 'played':
        if (view.playback?.lineKey !== input.lineKey || view.playback.clipId !== input.clipId) return false;
        event = { type: 'advanceDialogue' };
        break;
    }
    if (event === undefined) return false;
    if (!this.commit(event, from)) return false;
    this.settleSpeech();
    return true;
  }

  advanceUnrecorded(cue: object, lineKey: string): boolean {
    if (cue !== this.#cue || this.view()?.missingBeat !== lineKey || !this.commit({ type: 'advanceDialogue' })) return false;
    this.settleSpeech();
    return true;
  }

  advanceTime(cue: object, milliseconds: number): boolean {
    const view = this.view();
    if (cue !== this.#cue || view === null || view.waitMilliseconds === null ||
        !this.commit({ type: 'advanceTime', milliseconds })) return false;
    this.settleSpeech();
    return true;
  }

  /** Request host sleep if needed, then advance only after the host reports a later town day. */
  sleep(cue: object): boolean {
    const before = this.#sleepFromTownDay;
    const now = this.options.getTownDay;
    if (cue !== this.#cue || this.view()?.needsSleep !== true || before === null || now === undefined) return false;
    if (now() <= before) this.options.sleep?.();
    if (!(now() > before)) return false;
    const elapsed = this.#runtime.enabledEvents(this.#snapshot).find(({ type }) => type === 'advanceTime');
    if (elapsed === undefined || !this.commit(elapsed)) return false;
    this.settleSpeech();
    return true;
  }

  serialize(): string {
    return JSON.stringify({
      snapshot: this.#runtime.serialize(this.#snapshot), sleepFromTownDay: this.#sleepFromTownDay, speechTurn: this.#speechTurn,
    });
  }

  restore(serialized: string): void {
    const saved: unknown = JSON.parse(serialized);
    if (saved === null || typeof saved !== 'object' || !('snapshot' in saved) || typeof saved.snapshot !== 'string' ||
        !('sleepFromTownDay' in saved) || (saved.sleepFromTownDay !== null &&
          (typeof saved.sleepFromTownDay !== 'number' || !Number.isSafeInteger(saved.sleepFromTownDay)))) {
      throw new TypeError('Expected a declarative Family House save');
    }
    const speechTurn = readSpeechTurn('speechTurn' in saved ? saved.speechTurn : null);
    this.#snapshot = this.#runtime.restore(saved.snapshot);
    this.#sleepFromTownDay = saved.sleepFromTownDay;
    this.#speechTurn = speechTurn;
    this.invalidateCue();
    this.settleSpeech();
  }
}

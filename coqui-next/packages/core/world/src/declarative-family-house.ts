import { slotForStep, type HouseTurns, type QuestDoorwayMode, type SpeechResult, type TownPack } from '@coqui/contracts';
import { familyHouseHeld, isFamilyHouseRoom, type FamilyHouseInput } from './family-house';
import type { FamilyHouseView } from './family-house-session';
import { FAMILY_HOUSE_STEPS, houseQuestNumber, type FamilyHouseRoom, type FamilyHouseStep } from './family-house-steps';
import type { HouseChoice } from './family-house-table';
import { matchHouseSpeech } from './family-house-turns';
import { DEFAULT_MIN_SPEECH_CONFIDENCE } from './interaction';
import type { CompileQuestInput } from './quest-definition';
import { compileQuest, type QuestSnapshot } from './quest-machine';
import type { QuestEvent, QuestState } from './quest-model';
import { ownValue } from './quest-state';

interface HouseSpeechTurn {
  readonly step: FamilyHouseStep;
  readonly turnSlotId: string;
  readonly optionIds: readonly string[];
}

export interface DeclarativeFamilyHouseOptions {
  readonly mapStep?: (questId: string, stepId: string) => FamilyHouseStep;
  readonly mapRoom?: (roomId: string) => FamilyHouseRoom;
  readonly mapHeldItem?: (propId: string) => string;
  readonly speechAvailable?: boolean;
  readonly quietMode?: boolean;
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

  constructor(input: CompileQuestInput, private readonly options: DeclarativeFamilyHouseOptions = {}) {
    this.#runtime = compileQuest(input);
    this.#snapshot = this.#runtime.initial();
    this.#quietMode = options.quietMode ?? false;
    this.#speechAvailable = options.speechAvailable ?? false;
    this.settleSpeech();
  }

  get snapshot(): QuestSnapshot { return this.#snapshot; }
  get active(): boolean { return this.#runtime.view(this.#snapshot).outcome === 'active'; }

  private invalidateCue(): void { this.#cue = Object.freeze({}); }

  private commit(event: QuestEvent): boolean {
    const next = this.#runtime.step(this.#snapshot, event);
    if (sameContext(this.#snapshot.context, next.context)) return false;
    this.#snapshot = next;
    if (next.context.sleep === null) this.#sleepFromTownDay = null;
    this.invalidateCue();
    return true;
  }

  private objective() {
    return this.#runtime.objectives(this.#snapshot).find((objective) => objective.kind === 'step');
  }

  private get micReady(): boolean {
    return this.#speechAvailable && !this.#quietMode &&
      (this.options.matchSpeech !== undefined || this.options.recognizer !== undefined);
  }

  private settleSpeech(): void {
    if (this.micReady) return;
    // The reducer exposes a fallback only for a speech step in its target room with no audio playing.
    for (;;) {
      const fallback = this.#runtime.enabledEvents(this.#snapshot).find(({ type }) => type === 'speechUnavailable');
      if (fallback === undefined || !this.commit(fallback)) return;
    }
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
    const objective = this.objective();
    const pending = world.playback;
    const active = pending ?? objective ?? world.quests.find(({ status }) => status === 'active');
    const stepId = active?.stepId;
    const room = this.options.mapRoom?.(world.roomId) ?? (isFamilyHouseRoom(world.roomId) ? world.roomId : undefined);
    const step = world.outcome === 'completed' ? 'q15Done' : stepId == null || active === undefined ? undefined
      : this.options.mapStep?.(active.questId, stepId) ?? FAMILY_HOUSE_STEPS.find((id) => id === stepId);
    if (room === undefined || step === undefined) return null;
    const events = this.#runtime.enabledEvents(this.#snapshot);
    const playing = pending?.canAdvance === true ? pending : null;
    const lineKey = playing === null ? null : JSON.stringify([playing.questId, playing.stepId, playing.kind, playing.lineIndex]);
    const clipId = playing?.line.audioClipId ?? null;
    const speakerId = playing?.line.speakerId ?? null;
    const playback = lineKey !== null && clipId !== null && speakerId !== null
      ? { beat: lineKey, lineKey, clipId, speakerId } : null;
    const prop = events.find((event) => event.type === 'useHeld')?.propId ?? context.heldPropIds[0];
    const heldField = ownValue(context.fields, 'heldItemId');
    const item = typeof heldField === 'string' ? heldField
      : prop === undefined ? null : this.options.mapHeldItem?.(prop) ?? prop;
    const held = familyHouseHeld(item, events.some((event) => event.type === 'useHeld'));
    const waitMilliseconds = playing === null && context.sleep === null ? context.wait?.remainingMs ?? null : null;
    return {
      cue: this.#cue, step, quest: houseQuestNumber(step), room, playback, lineKey,
      missingBeat: playback === null ? lineKey : null,
      ...held,
      provenNeeds: context.provenNeeds, completedQuests: this.#runtime.completedQuestIds(this.#snapshot),
      choices: playing === null ? events.flatMap((event) =>
        event.type === 'choice' && houseChoice(event.optionId) ? [event.optionId] : []) : [],
      canSpeak: playing === null && this.micReady && events.some(({ type }) => type === 'speechRecognized'),
      doorTarget: objective === undefined ? null : this.#runtime.doorTarget(this.#snapshot, objective),
      doorway: objective?.doorway ?? 'guided',
      waitsForTimeout: playing === null && (waitMilliseconds !== null || events.some(({ type }) => type === 'idleTimeout')),
      waitMilliseconds,
      needsSleep: context.sleep?.roomId === world.roomId,
    };
  }

  private speechEvent(result: SpeechResult): QuestEvent | undefined {
    const objective = this.objective();
    const view = this.view();
    if (objective === undefined || view?.canSpeak !== true || result.error !== null) return undefined;
    const { trigger } = objective;
    const slot = trigger.kind === 'choice' ? trigger.speech?.turnSlotId
      : trigger.kind === 'speech' ? trigger.turnSlotId : undefined;
    if (slot === undefined) return undefined;
    const optionIds = trigger.kind === 'choice' ? trigger.options.map(({ optionId }) => optionId) : [];
    const turn = { step: view.step, turnSlotId: slot, optionIds };
    const match = this.options.matchSpeech === undefined ? this.matchDefaultSpeech(result, turn) : this.options.matchSpeech(result, turn);
    if (match === null) return undefined;
    return {
      type: 'speechRecognized', turnSlotId: slot,
      ...(match.optionId === undefined ? {} : { optionId: match.optionId }),
    };
  }

  private matchDefaultSpeech(result: SpeechResult, turn: HouseSpeechTurn): { readonly optionId?: string } | null {
    const config = this.options.recognizer;
    if (config === undefined) return null;
    const slot = slotForStep(config.houseTurns, turn.step);
    if (turn.step !== 'q0SayMami' && slot?.id !== turn.turnSlotId) return null;
    const match = matchHouseSpeech(config.pack, config.houseTurns, turn.step, result,
      config.minConfidence ?? DEFAULT_MIN_SPEECH_CONFIDENCE);
    if (match.kind === 'choice' && turn.optionIds.includes(match.option)) return { optionId: match.option };
    return match.kind === 'plain' && turn.optionIds.length === 0 ? {} : null;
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
    let event: QuestEvent | undefined;
    switch (input.kind) {
      case 'prop': event = { type: 'tap', entityId: input.id }; break;
      case 'npc': {
        // A single NPC tap can be authored as talkTo, tapAny, or an option entity.
        const matching = this.#runtime.enabledEvents(this.#snapshot).find((candidate) =>
          (candidate.type === 'talkTo' || candidate.type === 'giveProp') && candidate.npcId === input.id);
        event = matching ?? { type: 'tap', entityId: input.id };
        break;
      }
      case 'door': event = { type: 'useDoor', doorId: input.id }; break;
      case 'useHeld': event = this.#runtime.enabledEvents(this.#snapshot).find(({ type }) => type === 'useHeld'); break;
      case 'timeout': event = view.waitMilliseconds === null ? { type: 'idleTimeout' }
        : { type: 'advanceTime', milliseconds: view.waitMilliseconds }; break;
      case 'choice': event = { type: 'choice', optionId: input.option }; break;
      case 'speech': event = this.speechEvent(input.result); break;
      case 'played':
        if (view.playback?.lineKey !== input.lineKey || view.playback.clipId !== input.clipId) return false;
        event = { type: 'advanceDialogue' };
        break;
    }
    if (event === undefined) return false;
    const wasSleeping = this.#snapshot.context.sleep !== null;
    if (!this.commit(event)) return false;
    if (!wasSleeping && this.#snapshot.context.sleep !== null) this.#sleepFromTownDay = this.options.getTownDay?.() ?? null;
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
    return JSON.stringify({ snapshot: this.#runtime.serialize(this.#snapshot), sleepFromTownDay: this.#sleepFromTownDay });
  }

  restore(serialized: string): void {
    const saved: unknown = JSON.parse(serialized);
    if (saved === null || typeof saved !== 'object' || !('snapshot' in saved) || typeof saved.snapshot !== 'string' ||
        !('sleepFromTownDay' in saved) || (saved.sleepFromTownDay !== null &&
          (typeof saved.sleepFromTownDay !== 'number' || !Number.isSafeInteger(saved.sleepFromTownDay)))) {
      throw new TypeError('Expected a declarative Family House save');
    }
    this.#snapshot = this.#runtime.restore(saved.snapshot);
    this.#sleepFromTownDay = saved.sleepFromTownDay;
    this.invalidateCue();
    this.settleSpeech();
  }
}

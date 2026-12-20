import { slotForStep, type TownEvent } from '@coqui/contracts';
import { copyFlag, strings } from './data';
import {
  activeFamilyHouseDoorTarget, familyHouseBeat, familyHouseCanSpeak, finishFamilyHouseSleep, isFamilyHouseRoom, nextFamilyHouseDoor,
  reduceFamilyHouse, type FamilyHouseContent, type FamilyHouseContext, type FamilyHouseInput, type FamilyHousePlayback,
  type FamilyHouseState, type FamilyHouseTransition,
} from './family-house';
import { FAMILY_HOUSE_FLAG, readFamilyHouseFlag, restoreFamilyHouse, writeFamilyHouseFlag } from './family-house-save';
import { HOUSE_DRAWS, houseQuestNumber, type FamilyHouseStep } from './family-house-steps';
import { FAMILY_HOUSE_GRAPH, type HouseChoice } from './family-house-table';
import type { LearningOutcomes } from './learning';
import type { TownNavigation } from './navigation';
import { copyCheckpointData } from './world-checkpoint';
import type { WorldState } from './world-state';

export interface FamilyHouseOptions extends FamilyHouseContent {
  readonly gender?: 'boy' | 'girl';
  readonly speechAvailable?: boolean;
}

export interface FamilyHouseView {
  /** Use the same cue that originated a tap, playback, timeout or speech request. */
  readonly cue: object;
  readonly step: FamilyHouseStep;
  readonly quest: number;
  readonly room: FamilyHouseState['room'];
  readonly playback: FamilyHousePlayback | null;
  readonly missingBeat: string | null;
  readonly choices: readonly HouseChoice[];
  readonly canSpeak: boolean;
  readonly heldItemId: string | null;
  readonly heldPropId: string | null;
  readonly heldLiquidId: string | null;
  readonly heldCanDrink: boolean;
  readonly provenNeeds: readonly string[];
  readonly completedQuests: readonly string[];
  readonly doorTarget: string | null;
  readonly waitsForTimeout: boolean;
  readonly needsSleep: boolean;
}

export interface FamilyHouseSessionCheckpoint {
  readonly state: FamilyHouseState | null;
  readonly speechAvailable: boolean;
}

export class FamilyHouseSession {
  #state: FamilyHouseState | null = null;
  #cue: object = Object.freeze({});
  #speechAvailable: boolean;

  constructor(
    private readonly world: WorldState, private readonly options: FamilyHouseOptions,
    private readonly navigation: TownNavigation, private readonly learning: LearningOutcomes,
  ) {
    this.#speechAvailable = options.speechAvailable === true;
  }

  checkpoint(): FamilyHouseSessionCheckpoint {
    return copyCheckpointData({ state: this.#state, speechAvailable: this.#speechAvailable });
  }

  restoreCheckpoint(checkpoint: FamilyHouseSessionCheckpoint): void {
    this.#state = copyCheckpointData(checkpoint.state);
    this.#speechAvailable = checkpoint.speechAvailable;
    this.#cue = Object.freeze({});
  }

  get context(): FamilyHouseContext {
    return {
      ...this.options, pack: this.world.pack, gender: this.options.gender ?? 'boy',
      speechEnabled: this.#speechAvailable && !this.world.quietMode,
      minSpeechConfidence: this.world.interactions.values.minSpeechConfidence,
      canSpeak: (id) => this.learning.canSpeakFamilyHouseItem(id),
      mouthAttempts: (id) => this.learning.familyHouseMouthAttempts(id),
    };
  }

  private get eligible(): boolean {
    return this.world.isA1KidMode && this.world.currentBuildingId === 'family_house' &&
      isFamilyHouseRoom(this.world.currentRoomId);
  }

  private get flag() { return readFamilyHouseFlag(this.world.externalWorldFlags[FAMILY_HOUSE_FLAG]); }

  private current(context: FamilyHouseContext): FamilyHouseState | null {
    const room = this.world.currentRoomId;
    if (!this.eligible || !isFamilyHouseRoom(room)) return null;
    if (this.#state !== null && this.#state.room !== room) {
      this.#state = null;
      this.#cue = Object.freeze({});
    }
    return this.#state ??= restoreFamilyHouse(context, this.flag, room);
  }

  view(): FamilyHouseView | null {
    const context = this.context;
    const state = this.current(context);
    if (state === null) return null;
    const { step, room, heldItemId, heldPropId, heldLiquidId, heldCanDrink } = state;
    const beat = state.beats[0];
    const playback = beat === undefined ? null : familyHouseBeat(context, beat);
    const node = FAMILY_HOUSE_GRAPH[step];
    const choice = state.phase === 'turn' && beat === undefined &&
      (node.turn?.kind === 'choice' || node.turn?.kind === 'elige');
    return {
      cue: this.#cue, step, quest: houseQuestNumber(step), room, playback,
      missingBeat: beat !== undefined && playback === null ? beat : null,
      choices: choice ? ['yes', 'no'] : [], canSpeak: familyHouseCanSpeak(context, state),
      heldItemId, heldPropId, heldLiquidId, heldCanDrink, provenNeeds: [...state.provenNeeds],
      completedQuests: [...state.completedQuests], doorTarget: activeFamilyHouseDoorTarget(context, state),
      waitsForTimeout: beat === undefined && (state.phase === 'settle' || node.help !== undefined ||
        (state.phase === 'turn' && (node.turn?.kind === 'plain' || node.turn?.kind === 'tutorial' || familyHouseCanSpeak(context, state)))),
      needsSleep: state.phase === 'sleep' && beat === undefined,
    };
  }

  isActive(): boolean {
    const state = this.current(this.context);
    return state !== null && state.step !== 'q15Done';
  }

  reload(): void {
    this.#state = null;
    this.#cue = Object.freeze({});
    const state = this.current(this.context);
    if (state?.phase !== 'sleep') return;
    const fromDay = state.fields['pendingSleepFromDay'];
    if (typeof fromDay !== 'number' || this.world.townDay <= fromDay) return;
    const finished = finishFamilyHouseSleep(this.context, { ...state, beats: [] }, fromDay, this.world.townDay);
    if (finished !== null) this.commit(state, finished);
  }

  onQuietModeChanged(): void {
    this.#cue = Object.freeze({});
  }

  setSpeechAvailable(available: boolean): void {
    if (available === this.#speechAvailable) return;
    if (!available) this.apply(this.#cue, { kind: 'speechUnavailable' });
    this.#speechAvailable = available;
    this.#cue = Object.freeze({});
  }

  apply(cue: object, input: FamilyHouseInput): boolean {
    if (cue !== this.#cue) return false;
    const context = this.context;
    const state = this.current(context);
    if (state === null || cue !== this.#cue) return false;
    const patioDoor = state.step === 'q12GoPatio' && input.kind === 'door'
      ? nextFamilyHouseDoor(context, state.room, FAMILY_HOUSE_GRAPH.q12GoPatio.room) : null;
    const draws = state.phase === 'task' && input.kind === 'door' && patioDoor?.id === input.id &&
      patioDoor.targetRoomId === FAMILY_HOUSE_GRAPH.q12GoPatio.room &&
      !HOUSE_DRAWS.some((draw) => draw === state.fields['q12Draw']);
    const random = draws ? {
      draw: HOUSE_DRAWS[Math.floor(Math.max(0, Math.min(0.999999, this.world.rng.next())) * HOUSE_DRAWS.length)] ?? 'GP',
      ballsSwapped: this.world.rng.next() < 0.5,
    } : undefined;
    const result = reduceFamilyHouse(context, state, input, random);
    if (result === null) return false;
    this.commit(state, result);
    return true;
  }

  sleep(cue: object): TownEvent | null {
    if (cue !== this.#cue || this.view()?.needsSleep !== true || this.#state === null) return null;
    const state = this.#state;
    const pending = state.fields['pendingSleepFromDay'];
    const fromDay = typeof pending === 'number' ? pending : this.world.townDay;
    const event = this.world.townDay <= fromDay ? this.navigation.sleep() : null;
    const finished = finishFamilyHouseSleep(this.context, state, fromDay, this.world.townDay);
    if (finished !== null) this.commit(state, finished);
    if (event !== null) this.world.events.emit(event);
    return event;
  }

  private commit(previous: FamilyHouseState, result: FamilyHouseTransition): void {
    const { world } = this;
    const raw = this.flag;
    const ledger = { ...readFamilyHouseFlag(raw['taughtLedger']) };
    const quest = houseQuestNumber(result.actionStep ?? previous.step);
    if (result.check !== null) {
      this.learning.recordFamilyHouseCheck(result.check.itemId, result.check.passed, quest, ledger);
    }
    for (const item of result.met) {
      const met = this.learning.recordFamilyHouseMet(item);
      if (met !== null) ledger[met] = { quest, atMs: world.clock.nowMs() };
    }
    if (result.spoken !== null) this.learning.recordFamilyHouseSpeech(result.spoken);
    const state = result.state;
    const fields: Record<string, unknown> = { ...state.fields, lastEnteredRoomId: state.room };
    if (state.phase === 'sleep') fields['pendingSleepFromDay'] ??= world.townDay;
    if (state.step === 'q15Done') fields['pendingSleepFromDay'] = null;
    const used = result.turnUsed ?? (state.phase === 'turn' && previous.phase !== 'turn'
      ? slotForStep(this.options.houseTurns, state.step)?.id : null);
    if (used != null && strings(fields['lapPlan']).includes(used)) {
      for (const key of ['lapServed', 'roundServed']) fields[key] = [...new Set([...strings(fields[key]), used])];
    }
    fields['lapCompletedQuests'] = [...new Set([
      ...strings(fields['lapCompletedQuests']), ...state.completedQuests.filter((id) => !previous.completedQuests.includes(id)),
    ])];
    this.#state = { ...state, fields };
    this.#cue = Object.freeze({});
    const saved = writeFamilyHouseFlag(raw, this.#state, ledger);
    world.externalWorldFlags = { ...world.externalWorldFlags, [FAMILY_HOUSE_FLAG]: copyFlag(saved) };
    if (world.currentRoomId !== state.room) {
      world.currentRoomId = state.room;
      world.clearPrompt();
    }
    world.refresh();
  }
}

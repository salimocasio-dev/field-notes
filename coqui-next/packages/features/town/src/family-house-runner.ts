import {
  type Clock,
  type KeyValueStore,
  type ProgressStore,
  type Rng,
  type TownEngine,
  type TownEvent,
  type TownPack,
} from '@coqui/contracts';
import type { LoadedFamilyHouseQuests } from '@coqui/content';
import {
  compileQuest,
  DeclarativeFamilyHouseAdapter,
  FAMILY_HOUSE_ROOMS,
  houseQuestNumber,
  type CompiledQuest,
  type CompileQuestInput,
  type DeclarativeFamilyHouseView,
  type FamilyHouseInput,
  type FamilyHouseRoom,
  type QuestObjective,
  type QuestSnapshot,
} from '@coqui/world';
import { familyHouseSpatialRooms } from './family-house-spatial.ts';
import { shortestFamilyHouseDoorPath } from './family-house-targets.ts';
import {
  recordHouseOutcomes,
  speechTaken,
  type TaughtLedger,
} from './family-house-outcomes.ts';
import {
  FAMILY_HOUSE_FLAG,
  isRecord,
  migrateHouseFlag,
  stringArray,
  type HouseMigration,
} from './family-house-restore.ts';
import {
  LIFE_STAGE_KID,
  hasMovedOut,
  lifeStageOf,
  persistWorldFlags,
} from './save-store.ts';

const FAMILY_HOUSE_ROOM_VALUES: readonly FamilyHouseRoom[] = Object.values(FAMILY_HOUSE_ROOMS);

export function isFamilyHouseRoomId(value: string | null | undefined): value is FamilyHouseRoom {
  return value != null && FAMILY_HOUSE_ROOM_VALUES.some((room) => room === value);
}

export interface FamilyHouseRunnerDeps {
  readonly engine: TownEngine;
  readonly pack: TownPack;
  readonly progress: ProgressStore;
  readonly store: KeyValueStore;
  readonly clock: Clock;
  readonly rng: Rng;
  /** The validated quest pack; without it there is no house to run. */
  readonly quests: LoadedFamilyHouseQuests | undefined;
}

/** What may be tapped right now, by kind, and the room the current step is set in. */
export interface FamilyHouseTargets {
  readonly propIds: ReadonlySet<string>;
  readonly npcIds: ReadonlySet<string>;
  readonly doorIds: ReadonlySet<string>;
  readonly stepRoomId: string | null;
  /** The current step's JSON carries a help line: the house waits long for the learner first. */
  readonly hasHelpLine: boolean;
}

export interface FamilyHouseLine {
  readonly text: string;
  readonly speakerId: string | null;
  readonly clipId: string | null;
}

type Gender = 'boy' | 'girl';

interface Built {
  readonly engine: TownEngine;
  readonly pack: TownPack;
  readonly quests: LoadedFamilyHouseQuests;
  readonly gender: Gender;
  /** How many leading quests were done before this run began (they are not compiled). */
  readonly offset: number;
  /** Null once every quest was done before this run began: there is nothing to play. */
  readonly play: { readonly adapter: DeclarativeFamilyHouseAdapter; readonly runtime: CompiledQuest } | null;
  /** The story's saved fields when it is finished (no adapter), which the finished house still reads. */
  readonly fields?: Readonly<Record<string, unknown>>;
}

/** The flag and the town day it was read on: a pending sleep is only true for its own day. */
function expectedKey(flag: unknown, townDay: number): string {
  return JSON.stringify([flagJson(flag), townDay]);
}

function flagJson(value: unknown): string {
  return JSON.stringify(value ?? null);
}

const FIRST_QUEST_ID = 'quest_house_00';

const EMPTY_TARGETS: FamilyHouseTargets = {
  propIds: new Set(),
  npcIds: new Set(),
  doorIds: new Set(),
  stepRoomId: null,
  hasHelpLine: false,
};

/**
 * Runs the Family House on the unified Quest Factory: the validated JSON + Ink pack, compiled
 * once, played by `DeclarativeFamilyHouseAdapter`. It holds the house for engines that do not
 * play it themselves, keeps the learner's save flag, and writes what they learn to their progress.
 *
 * The story and the learner each have a room. The story's is the adapter's: it moves only by a
 * door the story itself takes (a step that leads to another room). The learner's is the engine's:
 * every other door of the house simply lets them through, at any step, so they are never shut out
 * of their own house. While the learner is in another room the story waits where it is: no line
 * plays, nothing times out, nothing they tap is answered, and the door back toward it is marked.
 */
export class FamilyHouseQuestRunner {
  #built: Built | null = null;
  #deviceSpeech = true;
  /**
   * The engine's `quest.family_house` flag (as JSON) and town day right after this runner loaded or wrote it.
   * The house is reused only while the engine still holds exactly this; any other flag or day was
   * put there by someone else, and the house is rebuilt from it.
   */
  #expected: string | null = null;
  #dirty = false;
  #sleepEvent: TownEvent | null = null;
  #speechAccepted = false;
  /** The last door that did not open was the story's own, and the story had not taken it yet. */
  #doorHeldByStory = false;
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

  // ----- building ---------------------------------------------------------------------------

  private input(
    deps: FamilyHouseRunnerDeps,
    quests: LoadedFamilyHouseQuests,
    gender: Gender,
    offset: number,
    extra: Partial<CompileQuestInput>,
  ): CompileQuestInput {
    return {
      manifest: quests.world,
      quests: quests.quests.slice(offset),
      rooms: familyHouseSpatialRooms(deps.pack, quests),
      gender,
      seed: 0,
      startTimeMs: deps.clock.nowMs(),
      ...(offset === 0
        ? {}
        : { completedQuestIds: quests.quests.slice(0, offset).map(({ questId }) => questId) }),
      ...extra,
    };
  }

  private assemble(
    deps: FamilyHouseRunnerDeps,
    quests: LoadedFamilyHouseQuests,
    gender: Gender,
    offset: number,
    extra: Partial<CompileQuestInput>,
    speech: boolean,
  ): NonNullable<Built['play']> {
    const { engine } = deps;
    const input = this.input(deps, quests, gender, offset, extra);
    const cues = quests.cues;
    const options = {
      cues,
      recognizer: { pack: deps.pack, houseTurns: quests.houseTurns },
      speechAvailable: speech,
      quietMode: engine.state.quietMode,
      getTownDay: () => engine.state.townDay,
      sleep: () => {
        this.#sleepEvent = engine.dispatch({ type: 'sleepAtHome' });
      },
    };
    return {
      adapter: new DeclarativeFamilyHouseAdapter(input, options),
      runtime: compileQuest({ ...input, houseCues: cues }),
    };
  }

  private fresh(deps: FamilyHouseRunnerDeps, quests: LoadedFamilyHouseQuests, gender: Gender): NonNullable<Built['play']> {
    const seed = Math.floor(deps.rng.next() * 2 ** 31);
    return this.assemble(deps, quests, gender, 0, { seed }, this.speechFor(deps.engine, false, false));
  }

  /** Quests done in an older save are not played again; what was in progress starts at its first step. */
  private migrated(
    deps: FamilyHouseRunnerDeps,
    quests: LoadedFamilyHouseQuests,
    gender: Gender,
    plan: HouseMigration,
  ): Pick<Built, 'offset' | 'play' | 'fields'> {
    if (plan.finished) {
      return { offset: quests.quests.length, play: null, fields: { ...plan.fields, ...plan.draws } };
    }
    const base = {
      seed: Math.floor(deps.rng.next() * 2 ** 31),
      ...(plan.startRoomId === null ? {} : { startRoomId: plan.startRoomId }),
    };
    // Quest 0 already carries one affordance note of its own; carried fields may add none.
    let allowedIssues = 0;
    const attempt = (extra: Partial<CompileQuestInput>): NonNullable<Built['play']> | null => {
      try {
        const play = this.assemble(
          deps,
          quests,
          gender,
          plan.completedCount,
          { ...base, ...extra },
          this.speechFor(deps.engine, plan.completedCount >= 1, plan.fields['firstHouseVisitDone'] === true),
        );
        const initial = play.runtime.initial();
        const issues = play.runtime.affordanceIssues(initial).length;
        const plainRun = Object.keys(extra).length === 0;
        if (plainRun) allowedIssues = issues;
        const blocked =
          (!plainRun && issues > allowedIssues) ||
          (play.runtime.view(initial).outcome === 'active' && play.runtime.enabledEvents(initial).length === 0);
        return blocked ? null : play;
      } catch {
        return null;
      }
    };
    const plain = attempt({});
    const carried = attempt({
      fields: plan.fields,
      draws: plan.draws,
      provenNeeds: plan.provenNeeds,
    });
    const play = carried ?? plain;
    if (play === null) throw new TypeError('Cannot resume the Family House from this save.');
    return { offset: plan.completedCount, play };
  }

  /** For tests: the adapter now playing, to tell whether the house was rebuilt. */
  playingAdapter(deps: FamilyHouseRunnerDeps): object | null {
    return this.ensure(deps)?.play?.adapter ?? null;
  }

  /** The mic the house is offered (see `gateSpeech`), from where the story stands. */
  private speechFor(engine: TownEngine, firstQuestDone: boolean, visited: boolean): boolean {
    return this.#deviceSpeech && !engine.state.quietMode && (!firstQuestDone || visited);
  }

  /** A pending sleep whose night is not today or yesterday is given the town day it is waiting on. */
  private repairedSleep(serialized: string, townDay: number): { text: string; repaired: boolean } {
    try {
      const wrapper: unknown = JSON.parse(serialized);
      if (!isRecord(wrapper) || typeof wrapper['snapshot'] !== 'string') return { text: serialized, repaired: false };
      const inner: unknown = JSON.parse(wrapper['snapshot']);
      const context = isRecord(inner) ? inner['context'] : null;
      const sleep = isRecord(context) ? context['sleep'] : null;
      if (sleep === null || sleep === undefined) return { text: serialized, repaired: false };
      // A night still owed is the town day itself; one day before it means the host already
      // slept. Any other day cannot be the night (and the quest's own `fromDay` counts calendar
      // days, not town days), so it is read as the night still owed.
      const written = wrapper['sleepFromTownDay'];
      if (typeof written === 'number' && Number.isSafeInteger(written) && written >= townDay - 1 && written <= townDay) {
        return { text: serialized, repaired: false };
      }
      return { text: JSON.stringify({ ...wrapper, sleepFromTownDay: townDay }), repaired: true };
    } catch {
      return { text: serialized, repaired: false };
    }
  }

  /** A v2 save, taken only when what it says about itself agrees; null means read it as an older save. */
  private restoredV2(
    deps: FamilyHouseRunnerDeps,
    quests: LoadedFamilyHouseQuests,
    gender: Gender,
    flag: Readonly<Record<string, unknown>>,
  ): Pick<Built, 'offset' | 'play' | 'fields'> | null {
    const from = flag['questFactoryFrom'];
    const serialized = flag['questFactory'];
    const script = flag['scriptState'];
    if (
      typeof serialized !== 'string' ||
      typeof from !== 'number' ||
      !Number.isInteger(from) ||
      from < 0 ||
      from >= quests.quests.length ||
      !isRecord(script) ||
      typeof script['step'] !== 'string'
    ) {
      return null;
    }
    const savedDone = new Set(stringArray(script['completedQuests']));
    if (!quests.quests.slice(0, from).every(({ questId }) => savedDone.has(questId))) return null;
    const { text, repaired } = this.repairedSleep(serialized, deps.engine.state.townDay);
    try {
      const play = this.assemble(
        deps,
        quests,
        gender,
        from,
        {},
        this.speechFor(deps.engine, from >= 1 || savedDone.has(FIRST_QUEST_ID), script['firstHouseVisitDone'] === true),
      );
      play.adapter.restore(text);
      const view = play.adapter.view();
      if (view === null || view.step !== script['step']) return null;
      const done = new Set(view.completedQuests);
      if (done.size !== savedDone.size || [...done].some((id) => !savedDone.has(id))) return null;
      if (repaired) this.#dirty = true;
      return { offset: from, play };
    } catch {
      return null;
    }
  }

  private restored(
    deps: FamilyHouseRunnerDeps,
    quests: LoadedFamilyHouseQuests,
    gender: Gender,
    flag: unknown,
    own: { readonly offset: number; readonly serialized: string; readonly speech: boolean } | null,
  ): Pick<Built, 'offset' | 'play' | 'fields'> {
    if (own !== null) {
      const play = this.assemble(deps, quests, gender, own.offset, {}, own.speech);
      play.adapter.restore(own.serialized);
      return { offset: own.offset, play };
    }
    if (isRecord(flag) && flag['v'] === 2) {
      const play = this.restoredV2(deps, quests, gender, flag);
      if (play !== null) return play;
    }
    if (!isRecord(flag) || Object.keys(flag).length === 0) {
      return { offset: 0, play: this.fresh(deps, quests, gender) };
    }
    // A save the unified runner cannot read as it stands is read as an older one, and the repair is written.
    this.#dirty = true;
    return this.migrated(deps, quests, gender, migrateHouseFlag(flag, quests));
  }

  /** The built house for this learner, or null when the learner is not in the Family House. */
  private ensure(deps: FamilyHouseRunnerDeps): Built | null {
    const { engine, pack, quests } = deps;
    if (quests === undefined) return null;
    const saved = engine.exportSave();
    const isKid =
      lifeStageOf(saved, engine.state.learnerLevel) === LIFE_STAGE_KID && !hasMovedOut(saved);
    if (
      !isKid ||
      engine.state.currentBuildingId !== 'family_house' ||
      !isFamilyHouseRoomId(engine.state.currentRoomId)
    ) {
      return null;
    }
    const gender: Gender = engine.state.appearance.sex === 'female' ? 'girl' : 'boy';
    const built = this.#built;
    const flagNow = expectedKey(saved.worldFlags[FAMILY_HOUSE_FLAG], engine.state.townDay);
    // A save that was loaded over this one (not written by this runner) is the learner's now.
    const ours = built !== null && built.engine === engine && this.#expected === flagNow;
    if (
      built !== null &&
      ours &&
      built.pack === pack &&
      built.quests === quests &&
      built.gender === gender
    ) {
      const play = built.play;
      if (play !== null) {
        const before = play.adapter.snapshot;
        play.adapter.setQuietMode(engine.state.quietMode);
        this.gateSpeech(built);
        // Quiet mode closes an open speaking turn: that is a change to write down.
        if (play.adapter.snapshot !== before) this.#dirty = true;
      }
      return built;
    }
    const sameLearner = built !== null && ours && built.pack === pack;
    const own =
      sameLearner && built.play !== null
        ? {
            offset: built.offset,
            serialized: built.play.adapter.serialize(),
            speech: this.speechFor(
              engine,
              built.offset >= 1 || built.play.runtime.completedQuestIds(built.play.adapter.snapshot).includes(FIRST_QUEST_ID),
              built.play.adapter.snapshot.context.fields['firstHouseVisitDone'] === true,
            ),
          }
        : null;
    this.#expected = flagNow;
    const next = this.restored(deps, quests, gender, saved.worldFlags[FAMILY_HOUSE_FLAG], own);
    this.#built = { engine, pack, quests, gender, ...next };
    this.gateSpeech(this.#built);
    return this.#built;
  }

  // ----- reading ----------------------------------------------------------------------------

  private finishedView(deps: FamilyHouseRunnerDeps, built: Built): DeclarativeFamilyHouseView {
    const room = deps.engine.state.currentRoomId;
    return {
      cue: Object.freeze({}),
      step: 'q15Done',
      quest: houseQuestNumber('q15Done'),
      room: isFamilyHouseRoomId(room) ? room : FAMILY_HOUSE_ROOMS.front,
      playback: null,
      lineKey: null,
      missingBeat: null,
      choices: [],
      canSpeak: false,
      heldItemId: null,
      heldPropId: null,
      heldLiquidId: null,
      heldCanDrink: false,
      provenNeeds: [],
      completedQuests: built.quests.quests.map(({ questId }) => questId),
      doorTarget: null,
      doorway: 'guided',
      waitMilliseconds: null,
      waitsForTimeout: false,
      needsSleep: false,
    };
  }

  /**
   * The story's room when the learner is somewhere else in the house while the story is on; null
   * when they are in it (or there is no story to be away from).
   */
  private awayFrom(deps: FamilyHouseRunnerDeps, play: NonNullable<Built['play']>): FamilyHouseRoom | null {
    if (!play.adapter.active) return null;
    const room = play.adapter.snapshot.context.roomId;
    return isFamilyHouseRoomId(room) && room !== deps.engine.state.currentRoomId ? room : null;
  }

  /**
   * The story as the screen shows it. With the learner in another room it is kept and waits: the
   * step, the quest and what is held stay, nothing is played or asked, and `doorTarget` is the
   * door that leads back toward the story's room.
   */
  private shown(
    deps: FamilyHouseRunnerDeps,
    play: NonNullable<Built['play']>,
  ): DeclarativeFamilyHouseView | null {
    const view = play.adapter.view();
    const storyRoom = this.awayFrom(deps, play);
    if (view === null || storyRoom === null) return view;
    const here = deps.engine.state.currentRoomId;
    const back = here === null ? [] : shortestFamilyHouseDoorPath(deps.pack, here, storyRoom);
    return {
      ...view,
      playback: null,
      lineKey: null,
      missingBeat: null,
      choices: [],
      canSpeak: false,
      heldCanDrink: false,
      doorTarget: back[0]?.doorId ?? null,
      doorway: 'guided',
      waitsForTimeout: false,
      waitMilliseconds: null,
      needsSleep: false,
    };
  }

  view(deps: FamilyHouseRunnerDeps): DeclarativeFamilyHouseView | null {
    const built = this.ensure(deps);
    if (built === null) return null;
    return built.play === null ? this.finishedView(deps, built) : this.shown(deps, built.play);
  }

  /** Whether the learner is in another room of the house than the one the story is in. */
  isAway(deps: FamilyHouseRunnerDeps): boolean {
    const play = this.ensure(deps)?.play;
    return play !== null && play !== undefined && this.awayFrom(deps, play) !== null;
  }

  /** The line that is playing now, with its words, for the caption. */
  playingLine(deps: FamilyHouseRunnerDeps): FamilyHouseLine | null {
    const play = this.ensure(deps)?.play;
    if (play === null || play === undefined || this.awayFrom(deps, play) !== null) return null;
    const line = play.runtime.view(play.adapter.snapshot).playback?.line;
    if (line === undefined || line.audioClipId === null) return null;
    return { text: line.text, speakerId: line.speakerId, clipId: line.audioClipId };
  }

  /**
   * Whether the last door that did not open was the story's own (it had not taken it yet: a line
   * was still being said). False when the engine itself would not let the learner through.
   */
  get doorHeldByStory(): boolean {
    return this.#doorHeldByStory;
  }

  /** Whether the last spoken answer was taken (not a miss, a redirect or an assisted close). */
  get lastSpeechAccepted(): boolean {
    return this.#speechAccepted;
  }

  /** The step the story asks for now (read-only, from the compiled quests), or null while a line plays. */
  objective(deps: FamilyHouseRunnerDeps): Extract<QuestObjective, { kind: 'step' }> | null {
    const play = this.ensure(deps)?.play;
    if (play === null || play === undefined || !play.adapter.active) return null;
    const found = play.runtime.objectives(play.adapter.snapshot).find((entry) => entry.kind === 'step');
    return found?.kind === 'step' ? found : null;
  }

  /** What may be tapped now: what the step asks for, never a hint's distractor. */
  targets(deps: FamilyHouseRunnerDeps): FamilyHouseTargets {
    const built = this.ensure(deps);
    const play = built?.play;
    if (built === null || play === null || play === undefined) return EMPTY_TARGETS;
    const view = play.adapter.view();
    if (view === null || !play.adapter.active) return EMPTY_TARGETS;
    const objective = play.runtime
      .objectives(play.adapter.snapshot)
      .find((entry) => entry.kind === 'step');
    const stepRoomId = objective?.targetRoomId ?? view.room;
    const hasHelpLine =
      objective !== undefined &&
      built.quests.quests.some(
        (quest) =>
          quest.questId === objective.questId &&
          quest.steps.some((step) => step.stepId === objective.stepId && step.helpLine !== undefined),
      );
    if (
      objective === undefined ||
      view.playback !== null ||
      view.missingBeat !== null ||
      view.needsSleep ||
      objective.targetRoomId !== view.room ||
      // In another room nothing the step asks for is at hand.
      this.awayFrom(deps, play) !== null
    ) {
      return { ...EMPTY_TARGETS, stepRoomId, hasHelpLine };
    }
    const { trigger } = objective;
    const ids: string[] = [];
    switch (trigger.kind) {
      case 'tap':
      case 'sleep':
        ids.push(trigger.entityId);
        break;
      case 'tapAny':
        ids.push(...trigger.entityIds);
        break;
      case 'talkTo':
      case 'giveProp':
        ids.push(trigger.npcId);
        break;
      case 'useDoor':
        ids.push(trigger.doorId);
        break;
      case 'choice':
        ids.push(...trigger.options.flatMap(({ entityIds }) => entityIds));
        break;
      default:
        break;
    }
    const world = built.quests.world;
    const propIds = new Set<string>();
    const npcIds = new Set<string>();
    const doorIds = new Set<string>();
    for (const id of ids) {
      if (world.npcs.includes(id)) npcIds.add(id);
      else if (world.doors.includes(id)) doorIds.add(id);
      else propIds.add(id);
    }
    return { propIds, npcIds, doorIds, stepRoomId, hasHelpLine };
  }

  /**
   * The saved shape of the house's fields the stage reads (`headlessPhase`, the door, the cast):
   * the quest's own fields plus the step, what is held and a phase worked out from the view.
   */
  scriptState(deps: FamilyHouseRunnerDeps): Readonly<Record<string, unknown>> | null {
    const built = this.ensure(deps);
    if (built === null) return null;
    const view = built.play === null ? this.finishedView(deps, built) : this.shown(deps, built.play);
    if (view === null) return null;
    return this.projection(built, view);
  }

  private phaseOf(built: Built, view: DeclarativeFamilyHouseView): string {
    if (view.needsSleep) return 'sleep';
    if (view.playback !== null) return 'intro';
    const play = built.play;
    const speechObjective =
      play !== null &&
      play.runtime.objectives(play.adapter.snapshot).some(
        (entry) => entry.kind === 'step' && entry.trigger.kind === 'speech',
      );
    if (view.canSpeak || speechObjective) return 'turn';
    if (view.waitMilliseconds !== null) return 'settle';
    return 'task';
  }

  private projection(built: Built, view: DeclarativeFamilyHouseView): Record<string, unknown> {
    const fields = built.play?.adapter.snapshot.context.fields ?? built.fields ?? {};
    return {
      ...fields,
      scriptVersion: 5,
      step: view.step,
      quest: view.quest,
      heldItemId: view.heldItemId,
      heldPropId: view.heldPropId,
      heldLiquidId: view.heldLiquidId,
      heldCanDrink: view.heldCanDrink,
      completedQuests: [...view.completedQuests].sort(),
      headlessPhase: this.phaseOf(built, view),
      headlessBeats: view.playback === null ? [] : [view.playback.lineKey],
      turnActive: view.canSpeak,
      turnModelPlaying: view.canSpeak && view.playback !== null,
      lastEnteredRoomId: view.room,
    };
  }

  // ----- changing ---------------------------------------------------------------------------

  /**
   * Reads the save again and writes down a migrated save or a changed turn. The learner is left in
   * the room they are in: the story waits in its own, and the door back toward it is marked.
   */
  reconcile(deps: FamilyHouseRunnerDeps): void {
    const built = this.ensure(deps);
    if (built === null || !this.#dirty) return;
    this.settle(deps, built, null, null);
  }

  /**
   * The mic the house is offered: the device's, unless Quiet mode is on, and (as before) only
   * Q0 is spoken on the first visit; later turns are answered by touch until the visit is done.
   * Worked out before every input, so it is steady within one input.
   */
  private gateSpeech(built: Built): void {
    const play = built.play;
    if (play === null) return;
    const snapshot = play.adapter.snapshot;
    const firstQuestDone =
      built.offset >= 1 || play.runtime.completedQuestIds(snapshot).includes(FIRST_QUEST_ID);
    const visited = snapshot.context.fields['firstHouseVisitDone'] === true;
    const wanted = this.speechFor(built.engine, firstQuestDone, visited);
    const before = play.adapter.snapshot;
    play.adapter.setSpeechAvailable(wanted);
    if (play.adapter.snapshot !== before) this.#dirty = true;
  }

  setSpeechAvailable(deps: FamilyHouseRunnerDeps, available: boolean): void {
    if (available === this.#deviceSpeech) return;
    const built = this.ensure(deps);
    this.#deviceSpeech = available;
    const play = built?.play;
    if (built === null || play === null || play === undefined) return;
    const before = play.adapter.snapshot;
    const view = play.adapter.view();
    this.gateSpeech(built);
    this.settle(deps, built, before, view?.quest ?? null, view?.step ?? null);
  }

  /** The step the story stands at, looked up past a reply that is still being said. */
  private stepNow(
    play: NonNullable<Built['play']>,
  ): Extract<QuestObjective, { kind: 'step' }> | undefined {
    const snapshot = play.adapter.snapshot;
    for (const from of [snapshot, play.runtime.afterResponse(snapshot)]) {
      const found = play.runtime.objectives(from).find((entry) => entry.kind === 'step');
      if (found?.kind === 'step') return found;
    }
    return undefined;
  }

  /**
   * Whether a door of the story's room is the story's own to answer now: the door it leads the
   * learner through (the next hop toward the step's room), a door the step in this room asks for
   * by name (knock on it, open it, close it, tap the house), or one its authored wrong-door hints
   * answer. Every other door of the house is only a way through, and is never the story's.
   */
  private storyDoor(
    built: Built,
    play: NonNullable<Built['play']>,
    view: DeclarativeFamilyHouseView,
    doorId: string,
  ): boolean {
    if (view.doorTarget === doorId) return true;
    const objective = this.stepNow(play);
    if (objective === undefined || objective.targetRoomId !== view.room) return false;
    const { trigger } = objective;
    const named =
      trigger.kind === 'useDoor'
        ? [trigger.doorId]
        : trigger.kind === 'tap'
          ? [trigger.entityId]
          : trigger.kind === 'tapAny'
            ? trigger.entityIds
            : trigger.kind === 'choice'
              ? trigger.options.flatMap(({ entityIds }) => entityIds)
              : [];
    if (named.includes(doorId)) return true;
    const step = built.quests.quests
      .find(({ questId }) => questId === objective.questId)
      ?.steps.find(({ stepId }) => stepId === objective.stepId);
    return (
      step?.wrongHints.some(
        ({ trigger: hint }) =>
          (hint.kind === 'useDoor' && hint.doorId === doorId) ||
          (hint.kind === 'tapAny' && hint.entityIds.includes(doorId)) ||
          (hint.kind === 'tap' && hint.entityId === doorId),
      ) === true
    );
  }

  /**
   * Whether the story takes the learner through this door now (its next hop toward another room,
   * or the way into the room a step is entered by), as opposed to a door a step asks something of
   * where it stands. A room picked on the house map may stand in for the first, never the second.
   */
  private leadsThrough(play: NonNullable<Built['play']>, view: DeclarativeFamilyHouseView, doorId: string): boolean {
    if (view.doorTarget !== doorId) return false;
    const objective = this.stepNow(play);
    if (objective === undefined) return false;
    return objective.targetRoomId !== view.room || objective.trigger.kind === 'enterRoom';
  }

  /** The room a door of the learner's room leads to, when that is a room of the house. */
  private roomBehind(deps: FamilyHouseRunnerDeps, doorId: string): FamilyHouseRoom | null {
    const here = deps.engine.state.currentRoomId;
    const door = here === null ? undefined : deps.pack.rooms[here]?.doorways.find(({ id }) => id === doorId);
    const target = door?.targetKind === 'room' ? door.targetRoomId : null;
    return isFamilyHouseRoomId(target) ? target : null;
  }

  /** The learner walks through a door of the house. The story is not told: it waits where it is. */
  private walkThrough(deps: FamilyHouseRunnerDeps, built: Built, doorId: string): boolean {
    const { engine } = deps;
    const roomId = this.roomBehind(deps, doorId);
    if (roomId === null) return false;
    engine.dispatch({ type: 'travelTo', buildingId: 'family_house', roomId });
    if (engine.state.currentRoomId !== roomId) return false;
    this.settle(deps, built, null, null);
    return true;
  }

  /**
   * A door the learner came to. In the story's room, a door that is the story's own now is given
   * to the story (and a "no" from it, while a line is still being said, is a no: the door is not
   * walked through behind its back). Any other door of the house is walked through.
   */
  private useDoor(
    deps: FamilyHouseRunnerDeps,
    built: Built,
    play: NonNullable<Built['play']>,
    cue: object,
    doorId: string,
    storyOwns: (view: DeclarativeFamilyHouseView) => boolean,
  ): boolean {
    const view = play.adapter.view();
    this.#doorHeldByStory = false;
    if (view === null || this.awayFrom(deps, play) !== null || !play.adapter.active || !storyOwns(view)) {
      return this.walkThrough(deps, built, doorId);
    }
    const before = play.adapter.snapshot;
    const handled = play.adapter.apply(cue, { kind: 'door', id: doorId });
    if (!handled && play.adapter.snapshot === before) {
      this.#doorHeldByStory = true;
      return false;
    }
    this.settle(deps, built, before, view.quest, view.step);
    return handled;
  }

  apply(deps: FamilyHouseRunnerDeps, cue: object, input: FamilyHouseInput): boolean {
    const built = this.ensure(deps);
    const play = built?.play;
    if (built === null || play === null || play === undefined) return false;
    if (input.kind === 'door') {
      return this.useDoor(deps, built, play, cue, input.id, (view) =>
        this.storyDoor(built, play, view, input.id),
      );
    }
    // In another room nothing of the story is answered: it waits in its own.
    if (this.awayFrom(deps, play) !== null) return false;
    const before = play.adapter.snapshot;
    const view = play.adapter.view();
    const handled = play.adapter.apply(cue, input);
    if (input.kind === 'speech') {
      const after = play.adapter.snapshot;
      this.#speechAccepted = handled && speechTaken(before, after, play.runtime) !== null;
    }
    if (!handled && play.adapter.snapshot === before) return false;
    this.settle(deps, built, before, view?.quest ?? null, view?.step ?? null);
    return handled;
  }

  /**
   * The learner picked a room on the house map: they walk there door by door. A door the story
   * leads them through on the way is given to the story, so it comes along; a door a step asks
   * something of (a knock, "open the door") is only walked through, so a pick never stands in for
   * what the step asks. Answers whether they got there.
   */
  walkTo(deps: FamilyHouseRunnerDeps, roomId: string): boolean {
    const { engine, pack } = deps;
    this.#doorHeldByStory = false;
    for (let hops = 0; hops < FAMILY_HOUSE_ROOM_VALUES.length; hops += 1) {
      const here = engine.state.currentRoomId;
      if (here === roomId) return true;
      const built = this.ensure(deps);
      const play = built?.play;
      const hop = here === null ? undefined : shortestFamilyHouseDoorPath(pack, here, roomId)[0];
      if (built === null || play === null || play === undefined || hop === undefined) return false;
      const cue = play.adapter.view()?.cue ?? {};
      const moved = this.useDoor(deps, built, play, cue, hop.doorId, (view) =>
        this.leadsThrough(play, view, hop.doorId),
      );
      if (!moved || engine.state.currentRoomId !== hop.nextRoomId) return false;
    }
    return engine.state.currentRoomId === roomId;
  }

  /** A line with no recording is moved past at once, so the house never waits on it. */
  advanceUnrecorded(deps: FamilyHouseRunnerDeps, cue: object, lineKey: string): boolean {
    const built = this.ensure(deps);
    const play = built?.play;
    if (built === null || play === null || play === undefined) return false;
    if (this.awayFrom(deps, play) !== null) return false;
    const before = play.adapter.snapshot;
    const view = play.adapter.view();
    const handled = play.adapter.advanceUnrecorded(cue, lineKey);
    if (handled) this.settle(deps, built, before, view?.quest ?? null, view?.step ?? null);
    return handled;
  }

  private sleepEventNow(): TownEvent | null {
    return this.#sleepEvent;
  }

  sleep(deps: FamilyHouseRunnerDeps, cue: object): TownEvent | null {
    const built = this.ensure(deps);
    const play = built?.play;
    if (built === null || play === null || play === undefined) return null;
    if (this.awayFrom(deps, play) !== null) return null;
    this.#sleepEvent = null;
    const before = play.adapter.snapshot;
    const view = play.adapter.view();
    const handled = play.adapter.sleep(cue);
    const event = this.sleepEventNow();
    if (handled || play.adapter.snapshot !== before) {
      this.settle(deps, built, before, view?.quest ?? null, view?.step ?? null);
    } else if (event !== null) {
      this.notify();
    }
    return event;
  }

  /**
   * After the house or the learner moved: write what the learner learned, take the learner along
   * when the story's own door led to another room, write the save, and tell the screen. A learner
   * who walked off on their own is never brought back: the story waits where it is.
   */
  private settle(
    deps: FamilyHouseRunnerDeps,
    built: Built,
    before: QuestSnapshot | null,
    quest: number | null,
    step: string | null = null,
  ): void {
    const { engine, pack, progress, clock } = deps;
    const play = built.play;
    const raw = engine.exportSave().worldFlags[FAMILY_HOUSE_FLAG];
    const prev = isRecord(raw) ? raw : {};
    let ledger: TaughtLedger = isRecord(prev['taughtLedger']) ? { ...prev['taughtLedger'] } : {};
    if (play !== null && before !== null && play.adapter.snapshot !== before) {
      ledger = recordHouseOutcomes({
        pack,
        progress,
        engine,
        step: step ?? '',
        nowMs: clock.nowMs(),
        quest: quest ?? 0,
        before,
        after: play.adapter.snapshot,
        ledger,
      });
    }
    const view = play === null ? this.finishedView(deps, built) : play.adapter.view();
    const storyRoom = play?.adapter.snapshot.context.roomId;
    if (
      before !== null &&
      storyRoom !== undefined &&
      storyRoom !== before.context.roomId &&
      isFamilyHouseRoomId(storyRoom) &&
      engine.state.currentRoomId !== storyRoom
    ) {
      engine.dispatch({ type: 'travelTo', buildingId: 'family_house', roomId: storyRoom });
    }
    this.#dirty = false;
    if (view !== null) this.persist(deps, built, view, prev, ledger);
    this.notify();
  }

  private persist(
    deps: FamilyHouseRunnerDeps,
    built: Built,
    view: DeclarativeFamilyHouseView,
    prev: Readonly<Record<string, unknown>>,
    ledger: TaughtLedger,
  ): void {
    const { engine, store, clock } = deps;
    const flag = {
      ...prev,
      v: 2,
      questFactory: built.play === null ? null : built.play.adapter.serialize(),
      questFactoryFrom: built.offset,
      questNumber: view.quest,
      heldItemId: view.heldItemId,
      heldPropId: view.heldPropId,
      heldLiquidId: view.heldLiquidId,
      heldCanDrink: view.heldCanDrink,
      taughtLedger: ledger,
      provenNeeds: [...(built.play?.adapter.snapshot.context.provenNeeds ?? stringArray(prev['provenNeeds']))].sort(),
      scriptState: this.projection(built, view),
    };
    const written = persistWorldFlags({
      store,
      engine,
      clock,
      worldFlags: { [FAMILY_HOUSE_FLAG]: flag },
    });
    void written.catch(() => {});
    // Both ways of writing put the flag into the engine before the first await, so what the
    // engine holds now is what this runner wrote (in the engine's own encoding).
    this.#expected = expectedKey(engine.exportSave().worldFlags[FAMILY_HOUSE_FLAG], engine.state.townDay);
  }
}


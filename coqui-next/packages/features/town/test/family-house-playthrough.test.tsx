import type * as TownScenes from '@coqui/town-scenes';
import {
  parseTownSave,
  townSaveToJson,
  type Rng,
  type TownEngine,
  type WordDictionary,
} from '@coqui/contracts';
import { OfflineDictionary, type LoadedFamilyHouseQuests, type LoadedTownPack } from '@coqui/content';
import type { FakeTownStage } from '@coqui/testing';
import { getTownScene, worldPointToLayout } from '@coqui/town-scenes';
import {
  compileQuest,
  FAMILY_HOUSE_ROOMS,
  HOUSE_DRAWS,
  type HouseDraw,
  type QuestObjective,
  type QuestSnapshot,
} from '@coqui/world';
import { act, fireEvent, screen, within, type RenderResult } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { familyHouseSpatialRooms } from '../src/family-house-spatial.ts';
import {
  extraFamilyHouseRoomTargets,
  FAMILY_HOUSE_FRONT_PORCH_BINDINGS,
  guideActorNpcId,
  resolveFamilyHouseTargetInput,
} from '../src/family-house-targets.ts';
import { resolveNpcName, resolveNpcShortName } from '../src/labels.ts';
import { resolveRoomTargetRows } from '../src/room-target-rows.ts';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  loadTestFamilyHouseQuests,
  openRoomTargets,
  readRepoText,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';
import { seedHouseSave } from './house-bot.ts';
import { porchMode, type PorchMode } from './porch-scene-modes.ts';

vi.mock('@coqui/town-scenes', async (importOriginal) => {
  const original = await importOriginal<typeof TownScenes>();
  const modes = await import('./porch-scene-modes.ts');
  return {
    ...original,
    getTownScene: (roomId: string) => modes.applyPorchMode(original.getTownScene(roomId)),
  };
});

afterEach(() => {
  porchMode.value = 'floor';
});

/**
 * Plays the real Day-1 beginning quests (Q0 to Q15) on the unified Quest Factory the way a learner
 * does: every input goes through the rendered UI (fake stage taps, doorway walks, sheet rows,
 * choice chips, mic, timers), never through the runner. The driver READS the saved quest state
 * with its own compiled copy of the quests, and takes the next input from the compiled objective
 * (what the quest itself asks for), then checks that the screen marks that very target.
 */

type Env = ReturnType<typeof createTownTestEnv>;
type ChoiceMode = 'chip' | 'target';
type Trigger = QuestObjective extends infer O ? (O extends { kind: 'step'; trigger: infer T } ? T : never) : never;
type StepObjective = Extract<QuestObjective, { kind: 'step' }>;

interface Pick {
  readonly yes: boolean;
  readonly mode: ChoiceMode;
}

interface RunPlan {
  readonly name: string;
  /** The quests' own seed: the ball draw (GG, GP, PG or PP) follows from it. */
  readonly draw: HouseDraw;
  /** How Q0 is answered: said into the mic, Quiet mode (no speaking), or a device that cannot listen. */
  readonly q0: 'mic' | 'quiet' | 'timeout';
  readonly q6: Pick;
  readonly q9Hungry: Pick;
  readonly q9Another: Pick;
  readonly q12Play: Pick;
  /** How the front porch is authored in town-scenes for this run. */
  readonly porch: PorchMode;
  /** Checkpoints: unmount and resume at the first sight of each step. `fresh` also rebuilds the engine from the saved JSON. */
  readonly checkpoints: Readonly<Record<string, 'same' | 'fresh'>>;
}

interface HouseNow {
  readonly finished: boolean;
  readonly step: string;
  readonly phase: string;
  readonly beats: readonly string[];
  readonly held: string | null;
  readonly room: string | null;
  readonly script: Readonly<Record<string, unknown>>;
  readonly snapshot: QuestSnapshot | null;
  readonly objective: StepObjective | null;
  readonly line: { readonly text: string; readonly speakerId: string | null; readonly clipId: string | null } | null;
}

let cachedDictionary: OfflineDictionary | null = null;

/** The shipped offline Spanish dictionary, so a word tap is checked against the real meanings. */
async function realDictionary(): Promise<OfflineDictionary> {
  if (cachedDictionary === null) {
    cachedDictionary = OfflineDictionary.load(readRepoText);
    await cachedDictionary.warm();
  }
  return cachedDictionary;
}

const STEP_CAP = 14;
const BEAT_CAP = 40;
const TOTAL_CAP = 900;
const STAGE_POINT = { x: 0.5, y: 0.5 } as const;

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** Quest seeds that give each ball draw, found by playing the quests headlessly to the ball game. */
const DRAW_SEEDS = new Map<HouseDraw, number>();

async function findDrawSeeds(): Promise<void> {
  if (DRAW_SEEDS.size === HOUSE_DRAWS.length) return;
  const pack = await loadActiveSpanishTownPack();
  // The draw does not follow small seeds, so the seeds tried are spread across the whole range.
  for (let index = 0; index < 64 && DRAW_SEEDS.size < HOUSE_DRAWS.length; index += 1) {
    const seed = Math.floor((((index + 1) * 0.6180339887) % 1) * 2 ** 31);
    const save = await seedHouseSave({ pack, step: 'q12Ball1', seed });
    const flag = save.worldFlags['quest.family_house'];
    const script = isRecord(flag) && isRecord(flag['scriptState']) ? flag['scriptState'] : {};
    const draw = HOUSE_DRAWS.find((candidate) => candidate === script['q12Draw']);
    if (draw !== undefined && !DRAW_SEEDS.has(draw)) DRAW_SEEDS.set(draw, seed);
  }
}

function seedFor(draw: HouseDraw): number {
  const seed = DRAW_SEEDS.get(draw);
  if (seed === undefined) throw new Error(`no seed gives the ${draw} draw`);
  return seed;
}

/** An rng that answers the same way each time: the house takes its quest seed from it once. */
function seedRng(seed: number): Rng {
  return { next: () => seed / 2 ** 31 };
}

function normalizeCaption(text: string): string {
  return text.replace(/[^\p{L}\p{N}]+/gu, ' ').trim().toLowerCase();
}

async function flush(): Promise<void> {
  await act(async () => {
    for (let i = 0; i < 25; i += 1) await Promise.resolve();
  });
}

/** Polls (UI flush plus a real macrotask) until `done()`, at most `UNTIL_TRIES` times. */
const UNTIL_TRIES = 400;
async function until(done: () => boolean): Promise<void> {
  for (let i = 0; i < UNTIL_TRIES && !done(); i += 1) {
    await flush();
    await new Promise<void>((resolve) => {
      setImmediate(resolve);
    });
  }
}

async function advance(ms: number): Promise<void> {
  await act(async () => {
    await vi.advanceTimersByTimeAsync(ms);
  });
  await flush();
}

/** The ids a step's trigger asks the learner to use. */
function triggerIds(trigger: Trigger): readonly string[] {
  switch (trigger.kind) {
    case 'tap':
    case 'sleep':
      return [trigger.entityId];
    case 'tapAny':
      return trigger.entityIds;
    case 'talkTo':
    case 'giveProp':
      return [trigger.npcId];
    case 'useDoor':
      return [trigger.doorId];
    case 'choice':
      return trigger.options.flatMap(({ entityIds }) => entityIds);
    default:
      return [];
  }
}

class Session {
  readonly seenCaptions: Set<string>;
  view: RenderResult | null = null;
  env: Env;
  wrapped: TownEngine;
  readonly runtime: ReturnType<typeof compileQuest>;
  readonly world: LoadedFamilyHouseQuests['world'];
  playCursor = 0;
  inputs = 0;
  lastInput = 'none';
  readonly stageMisses: string[] = [];
  readonly offstage = new Set<string>();
  readonly visited = new Set<string>();
  resumes = 0;
  floorTaps = 0;
  boundTaps = 0;
  quietTaps = 0;
  glowChecks = 0;
  personGuides = 0;
  doorGlows = 0;
  boundItemTaps = 0;
  micTurns = 0;

  constructor(
    readonly pack: LoadedTownPack,
    readonly quests: LoadedFamilyHouseQuests,
    readonly plan: RunPlan,
    readonly seed: number,
    readonly dictionary: WordDictionary,
    seenCaptions: Set<string>,
  ) {
    this.seenCaptions = seenCaptions;
    this.world = quests.world;
    ({ env: this.env, wrapped: this.wrapped } = this.build(null));
    // The driver's own copy of the quests, built the way the runner builds them for a boy.
    this.runtime = compileQuest({
      manifest: quests.world,
      quests: quests.quests,
      rooms: familyHouseSpatialRooms(pack, quests),
      gender: 'boy',
      seed,
      startTimeMs: this.env.host.clock.nowMs(),
      houseCues: quests.cues,
    });
  }

  build(save: ReturnType<typeof parseTownSave> | null): { env: Env; wrapped: TownEngine } {
    const env = createTownTestEnv({
      pack: this.pack,
      dictionary: this.dictionary,
      ...(save !== null ? { initialSave: save } : {}),
    });
    // The room asks the device whether it can listen: the `timeout` run is a device that cannot.
    if (this.plan.q0 === 'timeout') env.host.speechListener.isAvailable = false;
    // Audio never finishes by itself: the driver ends each line, so every caption is observable.
    env.host.clipPlayer.outcomes.shift = () => 'pending';
    return { env, wrapped: new WrappedAppTownEngine(env.townEngine, save ?? undefined) };
  }

  mount(): void {
    this.view = renderWithCoqui(
      { ...this.env.services, rng: seedRng(this.seed), townEngine: this.wrapped },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    this.playCursor = 0;
  }

  unmount(): void {
    this.view?.unmount();
    this.view = null;
  }

  /** Unmounts, optionally rebuilds the whole engine from the saved JSON, and mounts again. */
  async resume(mode: 'same' | 'fresh'): Promise<void> {
    this.unmount();
    this.resumes += 1;
    if (mode === 'fresh') {
      const save = parseTownSave(JSON.parse(JSON.stringify(townSaveToJson(this.wrapped.exportSave()))));
      ({ env: this.env, wrapped: this.wrapped } = this.build(save));
    }
    this.mount();
    await flush();
  }

  /** Reads the saved house: where it stands, and what the quests themselves ask for next. */
  read(): HouseNow {
    const flag = this.wrapped.exportSave().worldFlags['quest.family_house'];
    const script = isRecord(flag) && isRecord(flag['scriptState']) ? flag['scriptState'] : {};
    const factory = isRecord(flag) ? flag['questFactory'] : null;
    const rawBeats = script['headlessBeats'];
    const base = {
      step: typeof script['step'] === 'string' ? script['step'] : 'q0SayMami',
      phase: typeof script['headlessPhase'] === 'string' ? script['headlessPhase'] : 'task',
      beats: Array.isArray(rawBeats) ? rawBeats.filter((beat): beat is string => typeof beat === 'string') : [],
      held: typeof script['heldItemId'] === 'string' ? script['heldItemId'] : null,
      room: this.wrapped.state.currentRoomId,
      script,
    };
    if (typeof factory !== 'string' && isRecord(flag)) {
      return { ...base, finished: base.step === 'q15Done', snapshot: null, objective: null, line: null };
    }
    // Nothing is written until the first input: the learner is at the start of the quests.
    let snapshot: QuestSnapshot;
    if (typeof factory === 'string') {
      const wrapper: unknown = JSON.parse(factory);
      if (!isRecord(wrapper) || typeof wrapper['snapshot'] !== 'string') throw new Error('unreadable quest save');
      snapshot = this.runtime.restore(wrapper['snapshot']);
    } else {
      snapshot = this.runtime.initial();
    }
    const found = this.runtime.objectives(snapshot).find((entry) => entry.kind === 'step');
    const objective = found?.kind === 'step' ? found : null;
    const playback = this.runtime.view(snapshot).playback;
    return {
      ...base,
      finished: this.runtime.view(snapshot).outcome === 'completed',
      snapshot,
      objective,
      line:
        playback === null
          ? null
          : { text: playback.line.text, speakerId: playback.line.speakerId, clipId: playback.line.audioClipId },
    };
  }

  stage(): FakeTownStage {
    const created = [...this.env.host.townStageFactory.creations]
      .reverse()
      .find((entry) => !entry.stage.disposed);
    if (created === undefined) throw new Error('no live stage');
    return created.stage;
  }

  describeState(h: HouseNow): string {
    const trigger = h.objective?.trigger.kind ?? 'none';
    return `step=${h.step} (${h.objective?.stepId ?? 'no objective'}, ${trigger}) phase=${h.phase} room=${h.room ?? 'null'} beats=${String(h.beats.length)} held=${h.held ?? 'none'} lastInput=${this.lastInput}`;
  }

  kindOf(id: string): 'npc' | 'door' | 'prop' {
    return this.world.npcs.includes(id) ? 'npc' : this.world.doors.includes(id) ? 'door' : 'prop';
  }

  choiceFor(stepId: string): Pick {
    if (stepId.startsWith('q6JuiceOffer')) return this.plan.q6;
    if (stepId.startsWith('q9HungryChoice')) return this.plan.q9Hungry;
    if (stepId.startsWith('q9AnotherGuineo')) return this.plan.q9Another;
    return this.plan.q12Play;
  }
}

/** Finds the stage item id (as the snapshot really holds it) that taps to this house prop. */
function stageItemForProp(
  s: Session,
  room: string,
  propId: string,
): { readonly id: string; readonly position: boolean } | null {
  const stage = s.stage();
  const areas = s.pack.rooms[room]?.touchAreas ?? [];
  for (const item of stage.snapshot.items) {
    if (item.state === 'hidden') continue;
    const area = areas.find((candidate) => candidate.id === item.id);
    const input = resolveFamilyHouseTargetInput(room, item.id, area?.itemId ?? null);
    if (input.kind === 'prop' && input.id === propId) {
      return { id: item.id, position: item.position !== null };
    }
  }
  return null;
}

function tapSheetRow(name: string): boolean {
  const dialog = openRoomTargets();
  const rows = within(dialog).queryAllByRole('button', { name });
  const row = rows[0];
  if (row === undefined) {
    fireEvent.click(within(dialog).getByRole('button', { name: TOWN_WORDING.closeLabel }));
    return false;
  }
  fireEvent.click(row);
  return true;
}

function sheetNamesForProp(s: Session, room: string, propId: string): string[] {
  const flags = s.wrapped.exportSave().worldFlags;
  const rows = resolveRoomTargetRows(
    s.pack,
    s.pack.rooms[room],
    extraFamilyHouseRoomTargets(room, { step: s.read().step } as never, flags),
  );
  const names: string[] = [];
  for (const row of rows) {
    const input = resolveFamilyHouseTargetInput(room, row.id, row.itemId);
    if (input.kind !== 'prop' || input.id !== propId) continue;
    names.push(TOWN_WORDING.tapObjectSemantic(row.label));
  }
  return names;
}

/**
 * The screen marks what the quest asks for, and only that: every highlighted thing is a target the
 * quest accepts, each person to tap carries a guide, and the door to take is highlighted. Called
 * with the quest's own objective, at the moment the learner is about to act.
 */
function checkGlow(s: Session, h: HouseNow, objective: StepObjective, chosenId: string | null): void {
  const room = h.room;
  if (room === null) return;
  const stage = s.stage();
  const wanted = triggerIds(objective.trigger);
  const wantedProps = new Set(wanted.filter((id) => s.kindOf(id) === 'prop'));
  const wantedNpcs = new Set(wanted.filter((id) => s.kindOf(id) === 'npc'));
  const where = `${objective.stepId} (${s.describeState(h)})`;

  const onStage = new Set(
    stage.snapshot.actors.filter((actor) => actor.kind === 'npc').map((actor) => actor.id),
  );
  const guided = stage.snapshot.items
    .filter((item) => guideActorNpcId(item.id) !== null)
    .map((item) => guideActorNpcId(item.id) ?? '');
  const expectedGuides = [...wantedNpcs].filter((id) => onStage.has(id));
  expect([...guided].sort(), `${where}: people marked with a guide`).toEqual([...expectedGuides].sort());
  s.personGuides += guided.length;

  const glowing = stage.snapshot.items.filter(
    (item) => item.state === 'highlighted' && guideActorNpcId(item.id) === null,
  );
  for (const item of glowing) {
    const area = (s.pack.rooms[room]?.touchAreas ?? []).find((candidate) => candidate.id === item.id);
    const input = resolveFamilyHouseTargetInput(room, item.id, area?.itemId ?? null);
    expect(
      input.kind === 'prop' && wantedProps.has(input.id),
      `${where}: ${item.id} glows but the quest does not ask for it (asks for: ${wanted.join(', ') || 'nothing'})`,
    ).toBe(true);
  }
  if (chosenId !== null && s.kindOf(chosenId) === 'prop') {
    const target = stageItemForProp(s, room, chosenId);
    if (target !== null) {
      expect(glowing.map((item) => item.id), `${where}: ${target.id} must glow`).toContain(target.id);
      s.glowChecks += 1;
    }
  }
  if (chosenId !== null && s.kindOf(chosenId) === 'door') {
    const door = stage.snapshot.doorways.find((entry) => entry.id === chosenId);
    expect(door?.highlighted, `${where}: door ${chosenId} must be highlighted`).toBe(true);
    s.doorGlows += 1;
  }
}

/** Gives the quest one input of the learner's, through the screen. */
async function deliver(s: Session, h: HouseNow, kind: 'door' | 'npc' | 'prop', ids: readonly string[]): Promise<void> {
  s.inputs += 1;
  const useSheet = s.inputs % 5 === 0;
  const room = h.room;
  if (room === null) throw new Error('no room');
  const stage = s.stage();
  switch (kind) {
    case 'door': {
      const doorId = ids.find((id) => stage.snapshot.doorways.some((d) => d.id === id));
      if (doorId === undefined) throw new Error(`no doorway ${ids.join('|')} in ${room}`);
      s.lastInput = `door ${doorId}`;
      stage.emitTap({ kind: 'doorway', id: doorId }, STAGE_POINT);
      return;
    }
    case 'npc': {
      const npcId = ids.find((id) => stage.snapshot.actors.some((a) => a.id === id));
      if (npcId === undefined) throw new Error(`npc ${ids.join('|')} not in ${room} actors`);
      s.lastInput = `npc ${npcId}`;
      if (useSheet) {
        const name = TOWN_WORDING.tapNpcSemantic(resolveNpcName(s.pack, npcId) ?? npcId);
        if (tapSheetRow(name)) return;
      }
      stage.emitTap({ kind: 'actor', id: npcId }, STAGE_POINT);
      return;
    }
    case 'prop': {
      for (const propId of ids) {
        const names = sheetNamesForProp(s, room, propId);
        if (useSheet && names[0] !== undefined) {
          s.lastInput = `sheet ${names[0]} (${propId})`;
          if (tapSheetRow(names[0])) return;
        }
        const found = stageItemForProp(s, room, propId);
        if (found === null) continue;
        const scene = getTownScene(room);
        const anchor = scene?.props.find((prop) => (prop.touchAreaId ?? prop.id) === found.id);
        if (scene !== null && anchor !== undefined && !anchor.interactive && s.boundTaps % 2 === 0) {
          // The anchor prop is not interactive yet, so the stage reports a floor tap on its footprint.
          const point = worldPointToLayout(scene.floorSpace, anchor.position);
          s.lastInput = `floor ${found.id} (${propId})`;
          s.floorTaps += 1;
          s.boundTaps += 1;
          const before = JSON.stringify(s.read().script);
          stage.emitTap({ kind: 'point', point }, point);
          await flush();
          expect(JSON.stringify(s.read().script), `floor tap on ${found.id} acts, not walks`).not.toBe(before);
          return;
        }
        if (anchor !== undefined && !anchor.interactive) s.boundTaps += 1;
        if (
          anchor?.interactive === true &&
          FAMILY_HOUSE_FRONT_PORCH_BINDINGS.some((binding) => binding.sceneAnchorPropId === anchor.id)
        ) {
          s.boundItemTaps += 1;
        }
        s.lastInput = `item ${found.id} (${propId})`;
        stage.emitTap({ kind: 'item', id: found.id }, STAGE_POINT);
        return;
      }
      // The stage has no item for it: a learner would use the accessible target list.
      for (const propId of ids) {
        for (const name of sheetNamesForProp(s, room, propId)) {
          s.stageMisses.push(`${h.step}:${propId}`);
          s.lastInput = `sheet-fallback ${name} (${propId})`;
          if (tapSheetRow(name)) return;
        }
      }
      throw new Error(`no stage item or accessible target for prop ${ids.join('|')}`);
    }
  }
}

async function tapWordMeaning(caption: HTMLElement): Promise<boolean> {
  const words = Array.from(caption.querySelectorAll<HTMLButtonElement>('button[data-word]'));
  const word =
    words.find((candidate) => candidate.textContent.replace(/[^\p{L}]/gu, '').length >= 4) ?? words[0];
  if (word === undefined) return false;
  fireEvent.click(word);
  await flush();
  const status = caption.querySelector('[role="status"]');
  const parts = status === null ? [] : Array.from(status.querySelectorAll('span'));
  const meaning = parts.at(1)?.textContent.trim() ?? '';
  expect(meaning, `meaning popover for "${word.textContent}"`).not.toBe('');
  expect(document.querySelector('[data-noche-popover]')).not.toBeNull();
  fireEvent.click(word);
  await flush();
  return true;
}

/** A line is on the screen: it is shown, spoken by the right person, heard, and ended. */
async function playLine(s: Session, h: HouseNow): Promise<void> {
  const line = h.line;
  if (line === null || line.clipId === null) {
    throw new Error(`a line is playing but the quests have none to show at ${s.describeState(h)}`);
  }
  const clipId = line.clipId;
  const calls = s.env.host.clipPlayer.calls;
  const findPlay = () =>
    calls.slice(s.playCursor).find((call) => 'clipId' in call && call.clipId === clipId && 'finish' in call);
  const shownNow = (): string =>
    screen.queryByTestId('town-caption-card')?.querySelector('.town-caption-card__words')?.textContent ?? '';
  // The saved state moves on the instant a tap lands, but the audio request and the caption follow
  // on the next renders. Wait for them (never a fixed number of ticks).
  await until(
    () => findPlay() !== undefined && normalizeCaption(shownNow()) === normalizeCaption(line.text),
  );
  const play = findPlay();
  expect(play, `audio requested for ${clipId} at ${s.describeState(h)}`).toBeDefined();
  s.playCursor = calls.length;

  const caption = screen.getByTestId('town-caption-card');
  const shown = shownNow();
  expect(shown.trim(), `caption shown at ${s.describeState(h)}`).not.toBe('');
  expect(normalizeCaption(shown), `caption at ${s.describeState(h)}`).toBe(normalizeCaption(line.text));
  const speakerName = line.speakerId === null ? null : resolveNpcShortName(s.pack, line.speakerId);
  expect(caption.querySelector('.town-caption-speaker')?.textContent).toBe(speakerName ?? '__none__');
  if (line.speakerId !== null && !s.stage().snapshot.actors.some((actor) => actor.id === line.speakerId)) {
    s.offstage.add(line.speakerId);
  }

  if (!s.seenCaptions.has(normalizeCaption(shown))) {
    s.seenCaptions.add(normalizeCaption(shown));
    expect(await tapWordMeaning(caption), `a tappable word in "${shown}"`).toBe(true);
  }

  await act(async () => {
    if (play !== undefined && 'finish' in play) play.finish(true);
    for (let i = 0; i < 10; i += 1) await Promise.resolve();
  });
}

/** A speaking turn is open: the learner answers it aloud, or by the quiet-mode switch, or waits it out. */
async function answerSpeech(s: Session, h: HouseNow): Promise<void> {
  const micWrap = screen.queryByTestId('town-mic-wrap');
  if (s.plan.q0 === 'timeout') {
    expect(micWrap, 'no mic is offered on a device that cannot listen').toBeNull();
  }
  if (s.plan.q0 === 'quiet' && micWrap !== null) {
    s.lastInput = 'quiet mode';
    s.inputs += 1;
    s.quietTaps += 1;
    fireEvent.click(within(micWrap).getByRole('button', { name: TOWN_WORDING.quietModeOffSemantic }));
    return;
  }
  if (s.plan.q0 === 'mic' && micWrap !== null) {
    // Only Quest 0 is spoken on the first visit; every later turn is passed by the story itself.
    expect(h.step, 'a speaking turn on the first visit other than Quest 0').toBe('q0SayMami');
    const word = 'mami';
    s.micTurns += 1;
    s.lastInput = `mic ${word}`;
    s.inputs += 1;
    s.env.host.speechListener.outcomes.push({ alternatives: [word], error: null, msToSound: 120, confidence: 0.98 });
    fireEvent.click(within(micWrap).getByRole('button', { name: /Microphone/i }));
    return;
  }
  s.lastInput = 'wait (turn timeout)';
  await advance(12_500);
}

/** The learner's next input, taken from what the quests ask for. */
async function act1(s: Session, h: HouseNow): Promise<void> {
  const objective = h.objective;
  if (objective === null) {
    s.lastInput = 'wait (no objective)';
    await advance(1_500);
    return;
  }
  const stage = s.stage();
  if (objective.targetRoomId !== h.room) {
    const doorway = stage.snapshot.doorways.find((door) => door.highlighted);
    expect(doorway, `highlighted doorway toward ${objective.targetRoomId} from ${h.room ?? 'null'}`).toBeDefined();
    checkGlow(s, h, { ...objective, trigger: { kind: 'useDoor', doorId: doorway?.id ?? '' } as never }, doorway?.id ?? null);
    await deliver(s, h, 'door', [doorway?.id ?? '']);
    return;
  }
  const { trigger } = objective;
  switch (trigger.kind) {
    case 'speech':
      await answerSpeech(s, h);
      return;
    case 'wait':
      s.lastInput = 'wait';
      await advance(1_500);
      return;
    case 'useHeld': {
      const label =
        h.script['heldLiquidId'] != null ? TOWN_WORDING.drinkActionSemantic : TOWN_WORDING.eatActionSemantic;
      checkGlow(s, h, objective, null);
      s.lastInput = `use held (${label})`;
      s.inputs += 1;
      fireEvent.click(screen.getByRole('button', { name: label }));
      return;
    }
    case 'choice': {
      if (!trigger.buttons) {
        // A choice with no buttons is made by tapping what it is about (the small pot to water).
        const tapped = trigger.options.flatMap(({ entityIds }) => entityIds)[0];
        if (tapped === undefined) throw new Error(`${objective.stepId} has nothing to tap`);
        checkGlow(s, h, objective, tapped);
        await deliver(s, h, s.kindOf(tapped), [tapped]);
        return;
      }
      const pick = s.choiceFor(objective.stepId);
      const option = trigger.options.find((entry) => entry.optionId === (pick.yes ? 'yes' : 'no'));
      const entityId = option?.entityIds[0];
      if (pick.mode === 'target' && pick.yes && entityId !== undefined) {
        checkGlow(s, h, objective, entityId);
        await deliver(s, h, s.kindOf(entityId), [entityId]);
        return;
      }
      checkGlow(s, h, objective, null);
      const label = pick.yes ? TOWN_WORDING.choiceNodSemantic : TOWN_WORDING.choiceDeclineSemantic;
      s.lastInput = `choice ${label}`;
      s.inputs += 1;
      const chips = screen.getByTestId('town-house-choices');
      fireEvent.click(within(chips).getByRole('button', { name: label }));
      return;
    }
    default: {
      const ids = triggerIds(trigger);
      const first = ids[0];
      if (first === undefined) throw new Error(`cannot deliver ${trigger.kind} at ${s.describeState(h)}`);
      // A prop may be tapped on the scene or from the list; a person or a door has the one way.
      const kind = s.kindOf(first);
      const usable = ids.filter((id) => s.kindOf(id) === kind);
      checkGlow(s, h, objective, usable.find((id) => kind !== 'prop' || stageItemForProp(s, h.room ?? '', id) !== null) ?? first);
      await deliver(s, h, kind, usable);
    }
  }
}

async function playRun(s: Session, failures: string[]): Promise<void> {
  const perStep = new Map<string, number>();
  const checkpointDone = new Set<string>();
  s.mount();
  await flush();
  let total = 0;
  for (;;) {
    await flush();
    const h = s.read();
    if (h.objective !== null) s.visited.add(h.objective.stepId);
    if (h.finished) break;
    const stage = s.stage();
    expect(stage.snapshot.roomId, `stage shows ${h.room ?? 'null'} at ${h.step}`).toBe(h.room);
    expect(stage.snapshot.actors.some((actor) => actor.id === 'player')).toBe(true);

    const cp = s.plan.checkpoints[h.step];
    if (cp !== undefined && !checkpointDone.has(h.step) && h.beats.length === 0) {
      checkpointDone.add(h.step);
      const before = s.read();
      await s.resume(cp);
      const after = s.read();
      expect(after.step, `resume (${cp}) keeps the step`).toBe(before.step);
      expect(after.objective?.stepId, `resume (${cp}) keeps the quest step`).toBe(before.objective?.stepId);
      expect(after.room, `resume (${cp}) keeps the room`).toBe(before.room);
      expect(after.held, `resume (${cp}) keeps the held item`).toBe(before.held);
      expect(s.stage().snapshot.roomId).toBe(before.room);
      continue;
    }

    total += 1;
    const key = `${h.step}:${h.beats.length > 0 ? 'beat' : 'input'}`;
    const count = (perStep.get(key) ?? 0) + 1;
    perStep.set(key, count);
    const cap = h.beats.length > 0 ? BEAT_CAP : STEP_CAP;
    if (count > cap || total > TOTAL_CAP) {
      throw new Error(`DEADLOCK after ${String(count)} tries (total ${String(total)}): ${s.describeState(h)}`);
    }

    if (h.beats.length > 0) {
      try {
        await playLine(s, h);
      } catch (error) {
        failures.push(String(error));
        throw error;
      }
      continue;
    }
    if (h.phase === 'sleep') {
      s.lastInput = 'sleep button';
      s.inputs += 1;
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.sleepButton }));
      continue;
    }
    try {
      await act1(s, h);
    } catch (error) {
      throw new Error(`${String(error).slice(0, 300)}\n at ${s.describeState(h)}`, { cause: error });
    }
  }
}

/**
 * Quest steps no play can reach: `q13NeedHungry_alreadyEaten` needs the kitchen banana to be eaten
 * when the learner arrives, but the step before it (`q13WashHands`) always puts a fresh banana on
 * the table. Reported on the story, not played here.
 */
const UNREACHABLE_STEPS: readonly string[] = ['q13NeedHungry_alreadyEaten'];

/**
 * Speaking turns that open only after the first visit to the house is done (as before the cut-over,
 * only Quest 0 is spoken on the first visit). On the first visit the learner is assisted past them,
 * so a first-visit playthrough never stands on them.
 */
const LATER_VISIT_TURNS: readonly string[] = [
  'q1MeetAbuela_speech',
  'q5WaterSmall_speech',
  'q7Goodbye_speech',
  'q8GreetPapi_speech',
  'q10GivePapaGuineo_speech',
  'q12MeetSofia_speech',
  'q12Goodbye_speech',
];

/** Speakers heard from inside the house while the learner is still on the porch (by design). */
const INSIDE_SPEAKERS: readonly string[] = ['abuela', 'papa'];

const COVERAGE_PLANS: readonly RunPlan[] = [
  {
    name: 'says yes to everything, answers Q0 with the mic, ball draw GG',
    draw: 'GG',
    q0: 'mic',
    q6: { yes: true, mode: 'chip' },
    q9Hungry: { yes: true, mode: 'chip' },
    q9Another: { yes: true, mode: 'chip' },
    q12Play: { yes: true, mode: 'chip' },
    porch: 'floor',
    checkpoints: { q5PickWater1: 'same', q10PickGuineo: 'fresh', q14GoFront: 'same' },
  },
  {
    name: 'declines the juice, uses Quiet mode, ends the second banana early, plays the ball game (draw GP)',
    draw: 'GP',
    q0: 'quiet',
    q6: { yes: false, mode: 'chip' },
    q9Hungry: { yes: true, mode: 'chip' },
    q9Another: { yes: false, mode: 'chip' },
    q12Play: { yes: true, mode: 'chip' },
    porch: 'floor',
    checkpoints: { q5PickWater1: 'fresh', q10PickGuineo: 'same', q14GoFront: 'fresh' },
  },
  {
    name: 'answers by tapping the person or thing, ball draw PP, skips the first banana',
    draw: 'PP',
    q0: 'mic',
    q6: { yes: true, mode: 'target' },
    q9Hungry: { yes: false, mode: 'chip' },
    q9Another: { yes: true, mode: 'target' },
    q12Play: { yes: true, mode: 'target' },
    porch: 'floor',
    checkpoints: { q9HungryChoice: 'same', q12MeetSofia: 'same', q15GoBedroom: 'fresh' },
  },
  {
    name: 'porch props authored interactive (town-scenes flip): taps the banana choice, ball draw PG, Quiet mode',
    draw: 'PG',
    q0: 'quiet',
    q6: { yes: false, mode: 'chip' },
    q9Hungry: { yes: true, mode: 'target' },
    q9Another: { yes: false, mode: 'chip' },
    q12Play: { yes: true, mode: 'chip' },
    porch: 'interactive',
    checkpoints: { q5PickWater1: 'same', q10PickGuineo: 'fresh', q14GoFront: 'same' },
  },
  {
    name: 'a device that cannot listen (Q0 passes by waiting), declines the ball game',
    draw: 'GG',
    q0: 'timeout',
    q6: { yes: true, mode: 'chip' },
    q9Hungry: { yes: false, mode: 'chip' },
    q9Another: { yes: true, mode: 'chip' },
    q12Play: { yes: false, mode: 'chip' },
    porch: 'floor',
    checkpoints: { q5PickWater1: 'same', q10PickGuineo: 'fresh', q14GoFront: 'fresh' },
  },
];

describe('Family House Q0 to Q15 playthrough (fresh learner, real UI, unified quests)', () => {
  const visitedAcrossRuns = new Set<string>();
  const seenCaptions = new Set<string>();
  const failures: string[] = [];

  for (const plan of COVERAGE_PLANS) {
    it(
      `plays every quest to q15Done: ${plan.name}`,
      async () => {
        porchMode.value = plan.porch;
        vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval'] });
        try {
          await findDrawSeeds();
          const pack = await loadActiveSpanishTownPack();
          const quests = await loadTestFamilyHouseQuests(pack);
          const s = new Session(pack, quests, plan, seedFor(plan.draw), await realDictionary(), seenCaptions);
          s.mount();
          await flush();

          // Fresh learner: no save, so the first Character Creator shows.
          expect(screen.getByRole('heading', { name: TOWN_WORDING.creatorTitle })).toBeInTheDocument();
          fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.bodyKidOveralls }));
          fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.startButton }));
          await flush();
          expect(s.wrapped.exportSave().worldFlags['characterCreated']).toBe(true);
          expect(s.wrapped.state.currentRoomId).toBe(FAMILY_HOUSE_ROOMS.front);
          expect(s.read().step).toBe('q0SayMami');
          s.unmount();

          await playRun(s, failures);
          for (const step of s.visited) visitedAcrossRuns.add(step);

          const end = s.read();
          expect(end.step).toBe('q15Done');
          expect(end.room).toBe(FAMILY_HOUSE_ROOMS.bedroom);
          const flag = s.wrapped.exportSave().worldFlags['quest.family_house'];
          expect(isRecord(flag) ? flag['v'] : null).toBe(2);
          if (plan.q12Play.yes) expect(end.script['q12Draw']).toBe(plan.draw);
          expect(s.resumes, 'save and resume checkpoints').toBe(Object.keys(plan.checkpoints).length);
          expect(s.resumes).toBeGreaterThanOrEqual(3);
          expect(s.stageMisses, 'targets only reachable through the accessible list').toEqual([]);
          if (plan.porch === 'floor') {
            expect(s.floorTaps, 'taps on the porch props that are not interactive yet').toBeGreaterThan(0);
          } else {
            expect(s.floorTaps, 'interactive porch props never need the floor-tap path').toBe(0);
            expect(s.boundItemTaps, 'item taps on the interactive porch props').toBeGreaterThan(0);
          }
          expect(s.glowChecks, 'prop targets checked for glow').toBeGreaterThan(15);
          expect(s.personGuides, 'people marked with a guide when they are the one to tap').toBeGreaterThan(8);
          expect(s.doorGlows, 'doors checked for glow').toBeGreaterThan(3);
          expect(s.micTurns).toBe(plan.q0 === 'mic' ? 1 : 0);
          // Quiet mode is not kept across a restart, so a resumed run asks for it again at a turn.
          if (plan.q0 === 'quiet') expect(s.quietTaps).toBeGreaterThanOrEqual(1);
          else expect(s.quietTaps).toBe(0);
          for (const speaker of s.offstage) {
            expect(INSIDE_SPEAKERS, `${speaker} heard but not on stage`).toContain(speaker);
          }
        } finally {
          vi.useRealTimers();
        }
      },
      180_000,
    );
  }

  it('visits every step of the sixteen quests across the runs', async () => {
    const pack = await loadActiveSpanishTownPack();
    const quests = await loadTestFamilyHouseQuests(pack);
    const all = quests.quests.flatMap((quest) => quest.steps.map((step) => step.stepId));
    const missing = all.filter((id) => !visitedAcrossRuns.has(id) &&
        !UNREACHABLE_STEPS.includes(id) &&
        !LATER_VISIT_TURNS.includes(id),
    );
    expect(missing).toEqual([]);
  });

  it('every ball draw was played: GG, GP, PG and PP', () => {
    expect([...DRAW_SEEDS.keys()].sort()).toEqual([...HOUSE_DRAWS].sort());
  });
});

describe('The same story on the app engine that plays the house itself (one smoke run)', () => {
  it('follows what the screen marks from Q0 into Q3, resuming once from the saved JSON', async () => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval'] });
    try {
      const pack = await loadActiveSpanishTownPack();
      let env = createTownTestEnv({ pack, withFamilyHouse: true, dictionary: await realDictionary() });
      env.host.clipPlayer.outcomes.shift = () => 'pending';
      const mount = (current: Env) =>
        renderWithCoqui(
          { ...current.services, townEngine: current.townEngine },
          <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
        );
      let view = mount(env);
      await flush();
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.bodyKidOveralls }));
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.startButton }));
      await flush();
      const stageOf = (): FakeTownStage => {
        const created = [...env.host.townStageFactory.creations].reverse().find((e) => !e.stage.disposed);
        if (created === undefined) throw new Error('no live stage');
        return created.stage;
      };
      let resumed = false;
      for (let i = 0; i < 160; i += 1) {
        await flush();
        const house = env.townEngine.familyHouse;
        if (house === null) throw new Error('the engine plays no house');
        if (house.step === 'q4PickJuice' && house.playback === null) break;
        if (house.step === 'q3PickWater2' && !resumed) {
          resumed = true;
          const save = parseTownSave(JSON.parse(JSON.stringify(townSaveToJson(env.townEngine.exportSave()))));
          view.unmount();
          env = createTownTestEnv({ pack, withFamilyHouse: true, initialSave: save, dictionary: await realDictionary() });
          env.host.clipPlayer.outcomes.shift = () => 'pending';
          view = mount(env);
          await flush();
          expect(env.townEngine.familyHouse?.step).toBe('q3PickWater2');
          continue;
        }
        const calls = env.host.clipPlayer.calls;
        if (house.playback !== null) {
          await until(() => calls.some((call) => 'clipId' in call && call.clipId === house.playback?.clipId && 'finish' in call));
          const play = calls.find((call) => 'clipId' in call && call.clipId === house.playback?.clipId && 'finish' in call);
          await act(async () => {
            if (play !== undefined && 'finish' in play) play.finish(true);
            for (let n = 0; n < 10; n += 1) await Promise.resolve();
          });
          continue;
        }
        if (house.canSpeak) {
          env.host.speechListener.outcomes.push({ alternatives: ['mami'], error: null, msToSound: 120, confidence: 0.98 });
          fireEvent.click(within(screen.getByTestId('town-mic-wrap')).getByRole('button', { name: /Microphone/i }));
          continue;
        }
        // Tap what the screen marks: a doorway, a person with a guide, or a glowing thing.
        const stage = stageOf();
        const door = stage.snapshot.doorways.find((entry) => entry.highlighted);
        const guide = stage.snapshot.items.find((item) => guideActorNpcId(item.id) !== null);
        const glow = stage.snapshot.items.filter(
          (item) => item.state === 'highlighted' && guideActorNpcId(item.id) === null,
        );
        const one = glow.at(-1);
        if (guide !== undefined) {
          stage.emitTap({ kind: 'actor', id: guideActorNpcId(guide.id) ?? '' }, STAGE_POINT);
        } else if (one !== undefined) {
          stage.emitTap({ kind: 'item', id: one.id }, STAGE_POINT);
        } else if (door !== undefined) {
          stage.emitTap({ kind: 'doorway', id: door.id }, STAGE_POINT);
        } else {
          await advance(1_500);
        }
      }
      expect(resumed, 'the engine house was resumed from its saved JSON once').toBe(true);
      expect(env.townEngine.familyHouse?.step).toBe('q4PickJuice');
    } finally {
      vi.useRealTimers();
    }
  }, 120_000);
});
